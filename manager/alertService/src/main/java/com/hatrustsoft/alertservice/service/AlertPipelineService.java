package com.hatrustsoft.alertservice.service;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ObjectNode;
import com.hatrustsoft.alertservice.client.LlmClient;
import com.hatrustsoft.alertservice.client.OpenSearchClient;
import com.hatrustsoft.alertservice.client.PrometheusClient;
import org.springframework.beans.factory.ObjectProvider;
import org.springframework.beans.factory.annotation.Value;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.core.task.TaskExecutor;
import org.springframework.stereotype.Service;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Iterator;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map.Entry;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.Executor;
import java.util.concurrent.ForkJoinPool;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ConcurrentMap;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * AlertPipelineService
 */
@Service
public class AlertPipelineService {
    private static final Logger log = LoggerFactory.getLogger(AlertPipelineService.class);
    private static final double CPU_THRESHOLD_RATIO = 0.75;
    private static final double MEMORY_THRESHOLD_RATIO = 0.85;
    private static final long DEFAULT_EMAIL_COOLDOWN_SECONDS = 600;
    private static final long DEFAULT_LLM_ANALYSIS_TIMEOUT_SECONDS = 20;
    private static final int MAX_LOG_FINGERPRINT_SAMPLES = 3;

    private static final Pattern NAMESPACE_MATCHER_PATTERN = Pattern.compile("namespace\\s*=~?\\s*\"([^\"]+)\"");
    private static final Pattern SERVICE_MATCHER_PATTERN = Pattern.compile("(?:service|service_name|job|app)\\s*=~?\\s*\"([^\"]+)\"");
    private static final Pattern POD_HASH_SUFFIX_PATTERN = Pattern.compile("-[a-f0-9]{8,12}-[a-z0-9]{5}$");
    private static final Pattern POD_ORDINAL_SUFFIX_PATTERN = Pattern.compile("-\\d+$");

    private final PrometheusClient prometheusClient;
    private final OpenSearchClient openSearchClient;
    private final LlmClient llmClient;
    private final NotificationService notificationService;
    private final ObjectMapper objectMapper;
    private final long emailCooldownSeconds;
    private final long llmAnalysisTimeoutSeconds;
    private final Executor asyncExecutor;
    private final ConcurrentMap<String, Instant> lastEmailSentAtByScopeKey;

    public AlertPipelineService(
            PrometheusClient prometheusClient,
            OpenSearchClient openSearchClient,
            LlmClient llmClient,
            NotificationService notificationService,
            ObjectMapper objectMapper,
            @Value("${ALERT_EMAIL_COOLDOWN_SECONDS:600}") long emailCooldownSeconds,
            @Value("${ALERT_LLM_ANALYSIS_TIMEOUT_SECONDS:20}") long llmAnalysisTimeoutSeconds,
            ObjectProvider<TaskExecutor> asyncExecutorProvider) {
        this.prometheusClient = prometheusClient;
        this.openSearchClient = openSearchClient;
        this.llmClient = llmClient;
        this.notificationService = notificationService;
        this.objectMapper = objectMapper;
        this.emailCooldownSeconds = emailCooldownSeconds <= 0 ? DEFAULT_EMAIL_COOLDOWN_SECONDS : emailCooldownSeconds;
        this.llmAnalysisTimeoutSeconds = llmAnalysisTimeoutSeconds <= 0
                ? DEFAULT_LLM_ANALYSIS_TIMEOUT_SECONDS
                : llmAnalysisTimeoutSeconds;
        this.asyncExecutor = asyncExecutorProvider.getIfUnique(
                () -> command -> ForkJoinPool.commonPool().execute(command)
        );
        this.lastEmailSentAtByScopeKey = new ConcurrentHashMap<>();
    }

    public String runOnce(boolean sendEmail) {
        Map<String, JsonNode> metrics = prometheusClient.collectQueries();
        JsonNode logs = emptyOpenSearchHits();
        try {
            logs = openSearchClient.collectErrorWarnLogs();
        } catch (Exception ex) {
            log.error("Khong lay duoc log tu OpenSearch, tiep tuc danh gia anomaly bang Prometheus. reason={}", ex.getMessage());
        }

        boolean logAnomaly = hasErrorWarnLogs(logs);
        boolean metricAnomaly = hasPrometheusAnomaly(metrics);
        if (!logAnomaly && !metricAnomaly) {
            String skipped = "Khong phat hien bat thuong tu OpenSearch va Prometheus. Bo qua LLM.";
            log.info("{} sendEmail={}", skipped, sendEmail);
            return skipped;
        }

        log.info("Phat hien bat thuong. logAnomaly={} metricAnomaly={} sendEmail={}", logAnomaly, metricAnomaly, sendEmail);
        ImpactScope impactScope = detectImpactScope(metrics, logs);
        String impactSummary = buildImpactSummary(impactScope, logAnomaly, metricAnomaly);

        if (!sendEmail) {
            String prompt = buildPrompt(metrics, logs, impactSummary);
            String analysis = llmClient.analyze(prompt);
            String finalAnalysis = mergeImpactSummaryWithAnalysis(impactSummary, analysis);
            log.info("LLM da tra ve phan tich, do dai={} ky tu", analysis == null ? 0 : analysis.length());
            log.info("Alert pipeline completed. sendEmail=false emailSent=false logAnomaly={} metricAnomaly={}",
                    logAnomaly, metricAnomaly);
            return finalAnalysis;
        }

        String cooldownScopeKey = buildCooldownScopeKey(impactScope, logAnomaly, metricAnomaly);
        String earlyCooldownScopeKey = "early|" + cooldownScopeKey;
        String detailCooldownScopeKey = "detail|" + cooldownScopeKey;

        boolean earlyEmailSent = false;
        if (shouldSendEmail(earlyCooldownScopeKey)) {
            notificationService.sendAlert(buildEarlyAlertMessage(impactSummary));
            earlyEmailSent = true;
            log.info("Da gui email canh bao som.");
        } else {
            log.info("Bo qua gui email canh bao som do cooldown. cooldownScopeKey={} cooldownSeconds={}",
                    earlyCooldownScopeKey, emailCooldownSeconds);
        }

        boolean detailEmailScheduled = false;
        if (shouldSendEmail(detailCooldownScopeKey)) {
            detailEmailScheduled = true;
            sendDetailedAlertAsync(metrics, logs, impactSummary, detailCooldownScopeKey);
            log.info("Da len lich gui email chi tiet bat dong bo.");
        } else {
            log.info("Bo qua gui email chi tiet do cooldown. cooldownScopeKey={} cooldownSeconds={}",
                    detailCooldownScopeKey, emailCooldownSeconds);
        }

        log.info("Alert pipeline completed. sendEmail={} earlyEmailSent={} detailEmailScheduled={} logAnomaly={} metricAnomaly={}",
                sendEmail, earlyEmailSent, detailEmailScheduled, logAnomaly, metricAnomaly);
        return impactSummary;
    }

    private String buildEarlyAlertMessage(String impactSummary) {
        return impactSummary + "\n\n=== CANH BAO SOM ===\n"
                + "He thong da phat hien bat thuong va gui thong bao ngay lap tuc. "
                + "Phan tich chi tiet tu LLM se duoc gui bo sung sau.";
    }

    private void sendDetailedAlertAsync(Map<String, JsonNode> metrics, JsonNode logs, String impactSummary, String detailCooldownScopeKey) {
        CompletableFuture.supplyAsync(() -> {
                    String prompt = buildPrompt(metrics, logs, impactSummary);
                    return llmClient.analyze(prompt);
                }, asyncExecutor)
                .orTimeout(llmAnalysisTimeoutSeconds, TimeUnit.SECONDS)
                .whenComplete((analysis, throwable) -> {
                    if (throwable != null) {
                        lastEmailSentAtByScopeKey.remove(detailCooldownScopeKey);
                        if (isTimeoutException(throwable)) {
                            log.error("Het thoi gian phan tich LLM sau {} giay. detailCooldownScopeKey={}",
                                    llmAnalysisTimeoutSeconds, detailCooldownScopeKey);
                        } else {
                            log.error("Khong the gui email chi tiet bat dong bo. reason={}", throwable.getMessage(), throwable);
                        }
                        return;
                    }

                    try {
                        String finalAnalysis = mergeImpactSummaryWithAnalysis(impactSummary, analysis);
                        notificationService.sendAlert(finalAnalysis);
                        log.info("Da gui email chi tiet voi noi dung phan tich tu LLM. do dai={} ky tu", analysis == null ? 0 : analysis.length());
                    } catch (Exception ex) {
                        lastEmailSentAtByScopeKey.remove(detailCooldownScopeKey);
                        log.error("Khong the gui email chi tiet bat dong bo. reason={}", ex.getMessage(), ex);
                    }
                });
    }

    private boolean isTimeoutException(Throwable throwable) {
        Throwable current = throwable;
        while (current != null) {
            if (current instanceof TimeoutException) {
                return true;
            }
            current = current.getCause();
        }
        return false;
    }

    private ImpactScope detectImpactScope(Map<String, JsonNode> metrics, JsonNode logs) {
        ImpactScope scope = new ImpactScope();

        for (Entry<String, JsonNode> entry : metrics.entrySet()) {
            String query = entry.getKey();
            JsonNode response = entry.getValue();

            if (!"success".equalsIgnoreCase(response.path("status").asText())) {
                collectMatcherValues(query, NAMESPACE_MATCHER_PATTERN, scope.namespaces);
                collectMatcherValues(query, SERVICE_MATCHER_PATTERN, scope.services);
                continue;
            }

            JsonNode result = response.path("data").path("result");
            if (!result.isArray() || result.isEmpty()) {
                continue;
            }

            ImpactScope queryScope = new ImpactScope();
            boolean queryHasAnomaly = false;

            Iterator<JsonNode> iterator = result.elements();
            while (iterator.hasNext()) {
                JsonNode resultItem = iterator.next();
                double value = parsePrometheusValue(resultItem);
                if (Double.isNaN(value) || !isMetricAnomaly(query, value)) {
                    continue;
                }

                queryHasAnomaly = true;

                JsonNode metricNode = resultItem.path("metric");
                addIfPresent(queryScope.namespaces, readFirstNonBlank(metricNode,
                        "namespace",
                        "kubernetes_namespace",
                        "exported_namespace"
                ));
                addIfPresent(queryScope.services, readFirstNonBlank(metricNode,
                        "service",
                        "service_name",
                        "app",
                        "application",
                        "job"
                ));
                String pod = readFirstNonBlank(metricNode,
                        "pod",
                        "pod_name",
                        "kubernetes_pod_name"
                );
                addIfPresent(queryScope.pods, pod);
                addIfPresent(queryScope.services, inferServiceFromPodName(pod));
            }

            if (!queryHasAnomaly) {
                continue;
            }

            if (queryScope.namespaces.isEmpty()) {
                collectMatcherValues(query, NAMESPACE_MATCHER_PATTERN, queryScope.namespaces);
            }
            if (queryScope.services.isEmpty()) {
                collectMatcherValues(query, SERVICE_MATCHER_PATTERN, queryScope.services);
            }

            scope.namespaces.addAll(queryScope.namespaces);
            scope.services.addAll(queryScope.services);
            scope.pods.addAll(queryScope.pods);
        }

        if (scope.namespaces.isEmpty() && scope.services.isEmpty() && scope.pods.isEmpty()) {
            collectImpactScopeFromLogs(logs, scope);
        }
        return scope;
    }

    private void collectImpactScopeFromLogs(JsonNode logs, ImpactScope scope) {
        JsonNode hits = logs.path("hits").path("hits");
        if (!hits.isArray() || hits.isEmpty()) {
            return;
        }

        Iterator<JsonNode> iterator = hits.elements();
        while (iterator.hasNext()) {
            JsonNode source = iterator.next().path("_source");

            addIfPresent(scope.namespaces, readFirstNonBlank(source,
                    "kubernetes.namespace_name",
                    "kubernetes.namespace",
                    "namespace"
            ));

            String service = readFirstNonBlank(source,
                    "service_name",
                    "appName",
                    "kubernetes.container_name",
                    "kubernetes.labels.app",
                    "kubernetes.labels.app_kubernetes_io/name"
            );
            addIfPresent(scope.services, service);

            String pod = readFirstNonBlank(source,
                    "kubernetes.pod_name",
                    "pod_name"
            );
            addIfPresent(scope.pods, pod);
            addIfPresent(scope.services, inferServiceFromPodName(pod));
        }
    }

    private void collectMatcherValues(String query, Pattern pattern, Set<String> target) {
        if (query == null || query.isBlank()) {
            return;
        }

        Matcher matcher = pattern.matcher(query);
        while (matcher.find()) {
            String raw = matcher.group(1);
            if (raw == null || raw.isBlank()) {
                continue;
            }

            String[] splitValues = raw.split("\\|");
            for (String value : splitValues) {
                String cleaned = value.trim();
                if (cleaned.isEmpty() || cleaned.equals(".*") || cleaned.equals(".+")) {
                    continue;
                }
                addIfPresent(target, cleaned);
            }
        }
    }

    private String readFirstNonBlank(JsonNode node, String... fieldPaths) {
        for (String fieldPath : fieldPaths) {
            String value = readFieldValue(node, fieldPath);
            if (value != null && !value.isBlank()) {
                return value;
            }
        }
        return null;
    }

    private String readFieldValue(JsonNode node, String fieldPath) {
        if (node == null || node.isMissingNode() || node.isNull()) {
            return null;
        }

        JsonNode current = node;
        String[] pathSegments = fieldPath.split("\\\\.");
        for (String segment : pathSegments) {
            current = current.path(segment);
            if (current.isMissingNode()) {
                current = null;
                break;
            }
        }

        if (current != null && !current.isNull()) {
            String value = current.asText(null);
            if (value != null && !value.isBlank()) {
                return value;
            }
        }

        JsonNode flattened = node.get(fieldPath);
        if (flattened == null || flattened.isNull()) {
            return null;
        }
        String flattenedValue = flattened.asText(null);
        if (flattenedValue == null || flattenedValue.isBlank()) {
            return null;
        }
        return flattenedValue;
    }

    private String inferServiceFromPodName(String podName) {
        if (podName == null || podName.isBlank()) {
            return null;
        }

        String inferred = POD_HASH_SUFFIX_PATTERN.matcher(podName).replaceFirst("");
        inferred = POD_ORDINAL_SUFFIX_PATTERN.matcher(inferred).replaceFirst("");
        return inferred.isBlank() ? null : inferred;
    }

    private void addIfPresent(Set<String> target, String value) {
        if (value == null || value.isBlank()) {
            return;
        }
        target.add(value.trim());
    }

    private String buildImpactSummary(ImpactScope scope, boolean logAnomaly, boolean metricAnomaly) {
        StringBuilder summary = new StringBuilder();
        summary.append("=== TOM TAT DOI TUONG ANH HUONG ===\n");
        summary.append("- Nguon bat thuong: metricAnomaly=")
                .append(metricAnomaly)
                .append(", logAnomaly=")
                .append(logAnomaly)
                .append("\n");
        summary.append("- Namespace bi anh huong: ")
                .append(formatImpactValues(scope.namespaces))
                .append("\n");
        summary.append("- Service bi anh huong: ")
                .append(formatImpactValues(scope.services))
                .append("\n");
        summary.append("- Pod mau bi anh huong: ")
                .append(formatImpactValues(scope.pods));
        return summary.toString();
    }

    private String mergeImpactSummaryWithAnalysis(String impactSummary, String analysis) {
        if (analysis == null || analysis.isBlank()) {
            return impactSummary;
        }

        return impactSummary + "\n\n=== PHAN TICH TU LLM ===\n" + analysis;
    }

    private String formatImpactValues(Set<String> values) {
        if (values.isEmpty()) {
            return "khong xac dinh";
        }

        List<String> sorted = new ArrayList<>(values);
        Collections.sort(sorted);

        int maxItems = 8;
        int actualSize = Math.min(sorted.size(), maxItems);
        String joined = String.join(", ", sorted.subList(0, actualSize));

        if (sorted.size() > maxItems) {
            return joined + ", ...(" + sorted.size() + " muc)";
        }
        return joined;
    }

    private boolean shouldSendEmail(String cooldownScopeKey) {
        Instant now = Instant.now();
        Instant cooldownBoundary = now.minusSeconds(emailCooldownSeconds);

        lastEmailSentAtByScopeKey.entrySet().removeIf(entry -> entry.getValue().isBefore(cooldownBoundary));

        Instant existing = lastEmailSentAtByScopeKey.putIfAbsent(cooldownScopeKey, now);
        if (existing == null) {
            return true;
        }

        if (existing.isBefore(cooldownBoundary)) {
            return lastEmailSentAtByScopeKey.replace(cooldownScopeKey, existing, now);
        }

        return false;
    }

    private String buildCooldownScopeKey(ImpactScope scope, boolean logAnomaly, boolean metricAnomaly) {
        List<String> namespaces = new ArrayList<>(scope.namespaces);
        Collections.sort(namespaces);

        List<String> services = new ArrayList<>(scope.services);
        Collections.sort(services);

        String namespaceToken = namespaces.isEmpty() ? "unknown" : String.join(",", namespaces);
        String serviceToken = services.isEmpty() ? "unknown" : String.join(",", services);

        return "metric=" + metricAnomaly
                + "|log=" + logAnomaly
                + "|ns=" + namespaceToken
                + "|svc=" + serviceToken;
    }

    private String buildAnomalyFingerprint(Map<String, JsonNode> metrics, JsonNode logs, boolean logAnomaly, boolean metricAnomaly) {
        List<String> parts = new ArrayList<>();
        parts.add("log:" + logAnomaly);
        parts.add("metric:" + metricAnomaly);

        if (metricAnomaly) {
            parts.addAll(extractMetricAnomalyTokens(metrics));
        }
        if (logAnomaly) {
            parts.addAll(extractLogAnomalyTokens(logs));
        }

        Collections.sort(parts);
        return sha256Hex(String.join("|", parts));
    }

    private List<String> extractMetricAnomalyTokens(Map<String, JsonNode> metrics) {
        List<String> tokens = new ArrayList<>();

        for (Entry<String, JsonNode> entry : metrics.entrySet()) {
            String query = entry.getKey();
            JsonNode response = entry.getValue();
            String normalizedQuery = normalizeText(query);

            if (!"success".equalsIgnoreCase(response.path("status").asText())) {
                tokens.add("metric-status:" + normalizedQuery);
                continue;
            }

            JsonNode result = response.path("data").path("result");
            if (!result.isArray() || result.isEmpty()) {
                continue;
            }

            Iterator<JsonNode> iterator = result.elements();
            while (iterator.hasNext()) {
                double value = parsePrometheusValue(iterator.next());
                if (Double.isNaN(value)) {
                    continue;
                }

                if (isMetricAnomaly(query, value)) {
                    tokens.add("metric:" + normalizedQuery + "=" + formatValue(value));
                }
            }
        }

        if (tokens.isEmpty()) {
            tokens.add("metric:generic");
        }

        Collections.sort(tokens);
        return tokens;
    }

    private List<String> extractLogAnomalyTokens(JsonNode logs) {
        List<String> tokens = new ArrayList<>();
        JsonNode hits = logs.path("hits").path("hits");

        if (!hits.isArray() || hits.isEmpty()) {
            tokens.add("log:generic");
            return tokens;
        }

        int maxSamples = Math.min(MAX_LOG_FINGERPRINT_SAMPLES, hits.size());
        for (int i = 0; i < maxSamples; i++) {
            JsonNode source = hits.path(i).path("_source");
            String message = firstNonBlank(
                    source.path("message").asText(null),
                    source.path("log").asText(null),
                    source.path("event").path("original").asText(null)
            );
            tokens.add("log:" + normalizeText(message));
        }

        Collections.sort(tokens);
        return tokens;
    }

    private String firstNonBlank(String... values) {
        for (String value : values) {
            if (value != null && !value.isBlank()) {
                return value;
            }
        }
        return "log-anomaly";
    }

    private String normalizeText(String input) {
        if (input == null || input.isBlank()) {
            return "na";
        }

        String normalized = input.toLowerCase(Locale.ROOT)
                .replaceAll("\\d+", "#")
                .replaceAll("[a-f0-9-]{16,}", "#")
                .replaceAll("\\s+", " ")
                .trim();

        if (normalized.length() > 180) {
            return normalized.substring(0, 180);
        }

        return normalized;
    }

    private String formatValue(double value) {
        return String.format(Locale.ROOT, "%.4f", value);
    }

    private String sha256Hex(String value) {
        try {
            MessageDigest digest = MessageDigest.getInstance("SHA-256");
            byte[] bytes = digest.digest(value.getBytes(StandardCharsets.UTF_8));
            StringBuilder hex = new StringBuilder(bytes.length * 2);
            for (byte b : bytes) {
                hex.append(String.format(Locale.ROOT, "%02x", b));
            }
            return hex.toString();
        } catch (NoSuchAlgorithmException ex) {
            log.warn("Khong ho tro SHA-256, su dung hashCode cho fingerprint.");
            return Integer.toHexString(value.hashCode());
        }
    }

    private boolean hasErrorWarnLogs(JsonNode logs) {
        JsonNode hits = logs.path("hits").path("hits");
        return hits.isArray() && hits.size() > 0;
    }

    private boolean hasPrometheusAnomaly(Map<String, JsonNode> metrics) {
        for (Entry<String, JsonNode> entry : metrics.entrySet()) {
            String query = entry.getKey();
            JsonNode response = entry.getValue();

            if (!"success".equalsIgnoreCase(response.path("status").asText())) {
                log.warn("Prometheus query tra ve status khong thanh cong. query={}", query);
                return true;
            }

            JsonNode result = response.path("data").path("result");
            if (!result.isArray() || result.isEmpty()) {
                continue;
            }

            Iterator<JsonNode> iterator = result.elements();
            while (iterator.hasNext()) {
                double value = parsePrometheusValue(iterator.next());
                if (Double.isNaN(value)) {
                    continue;
                }
                log.info("Prometheus sample: query='{}' value={}", query, value);
                if (isMetricAnomaly(query, value)) {
                    log.warn("Phat hien metric anomaly: query='{}' value={}", query, value);
                    return true;
                }
            }
        }
        return false;
    }

    private boolean isMetricAnomaly(String query, double value) {
        String normalized = query.toLowerCase(Locale.ROOT);

        if (containsComparator(normalized)) {
            return value > 0;
        }

        if (normalized.contains("up")) {
            if (normalized.contains("== 0") || normalized.contains("==0")) {
                return value > 0;
            }
            return value < 1;
        }

        if (normalized.contains("5..")
                || normalized.contains("error")
                || normalized.contains("exception")
                || normalized.contains("fail")) {
            return value > 0;
        }

        if (normalized.contains("cpu")) {
            return exceedsRatioThreshold(value, CPU_THRESHOLD_RATIO);
        }

        if (normalized.contains("memory") || normalized.contains("mem")) {
            return exceedsRatioThreshold(value, MEMORY_THRESHOLD_RATIO);
        }

        return false;
    }

    private boolean containsComparator(String query) {
        return query.contains(">") || query.contains("<") || query.contains("==") || query.contains("!=");
    }

    private boolean exceedsRatioThreshold(double value, double ratioThreshold) {
        if (value >= 0 && value <= 1) {
            return value >= ratioThreshold;
        }
        if (value >= 0 && value <= 100) {
            return value >= (ratioThreshold * 100);
        }
        return false;
    }

    private double parsePrometheusValue(JsonNode resultItem) {
        JsonNode valueNode = resultItem.path("value");
        if (!valueNode.isArray() || valueNode.size() < 2) {
            return Double.NaN;
        }
        try {
            return Double.parseDouble(valueNode.path(1).asText());
        } catch (NumberFormatException ignored) {
            return Double.NaN;
        }
    }

    private String buildPrompt(Map<String, JsonNode> metrics, JsonNode logs, String impactSummary) {
        try {
            return """
                    Phan tich cac tin hieu ben duoi va tra loi HOAN TOAN bang tieng Viet:
                    1) Bat thuong chinh
                    2) Nguyen nhan kha nang cao
                    3) Muc do khan cap
                    4) De xuat khac phuc

                    Bat buoc neu ro namespace va service cu the tu du lieu dau vao, khong duoc noi chung chung.

                    %s

                    So lieu Prometheus:
                    %s

                    Log OpenSearch:
                    %s
                    """.formatted(
                    impactSummary,
                    objectMapper.writerWithDefaultPrettyPrinter().writeValueAsString(metrics),
                    objectMapper.writerWithDefaultPrettyPrinter().writeValueAsString(logs)
            );
        } catch (Exception ex) {
            throw new IllegalStateException("Khong the tao prompt cho LLM", ex);
        }
    }

    private static final class ImpactScope {
        private final Set<String> namespaces = new LinkedHashSet<>();
        private final Set<String> services = new LinkedHashSet<>();
        private final Set<String> pods = new LinkedHashSet<>();
    }

    private JsonNode emptyOpenSearchHits() {
        ObjectNode root = objectMapper.createObjectNode();
        ObjectNode hits = objectMapper.createObjectNode();
        hits.putArray("hits");
        root.set("hits", hits);
        return root;
    }
}