package com.hatrustsoft.alertservice.client;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.hatrustsoft.alertservice.config.AlertProperties;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.http.MediaType;
import org.springframework.stereotype.Component;
import org.springframework.web.client.RestClient;

@Component
public class OpenAiLlmClient implements LlmClient {
    private static final Logger log = LoggerFactory.getLogger(OpenAiLlmClient.class);

    private static final String SYSTEM_PROMPT =
            "Ban la tro ly SRE. Hay tom tat bat thuong va de xuat cach xu ly. " +
            "Bat buoc tra loi hoan toan bang tieng Viet, khong dung tieng Anh.";

    private final RestClient restClient;
    private final ObjectMapper objectMapper;
    private final AlertProperties properties;

    public OpenAiLlmClient(RestClient.Builder builder, ObjectMapper objectMapper, AlertProperties properties) {
        this.restClient = builder
                .baseUrl(properties.llm().endpoint())
                .build();
        this.objectMapper = objectMapper;
        this.properties = properties;
    }

    @Override
    public String analyze(String prompt) {
        String apiKey = properties.llm().apiKey();
        if (apiKey == null || apiKey.isBlank()) {
            log.warn("OPENAI_API_KEY chua duoc cau hinh, bo qua goi OpenAI");
            return "Khoa API LLM chua duoc cau hinh. Bo qua phan tich.";
        }

        String raw;
        boolean usedResponsesApi = true;
        try {
            String responsesPath = buildApiPath("/responses");
            String responsesPayload = buildResponsesPayload(prompt);
            log.info("Dang goi OpenAI Responses API. endpoint={} path={} model={} promptChars={} store=true",
                    properties.llm().endpoint(), responsesPath, properties.llm().model(), prompt == null ? 0 : prompt.length());

            raw = restClient.post()
                    .uri(responsesPath)
                    .header("Authorization", "Bearer " + apiKey)
                    .contentType(MediaType.APPLICATION_JSON)
                    .body(responsesPayload)
                    .retrieve()
                    .body(String.class);
        } catch (Exception ex) {
            usedResponsesApi = false;
            log.warn("Goi OpenAI Responses API that bai: {}. Thu fallback Chat Completions.", ex.getMessage());

            try {
                String chatCompletionsPath = buildApiPath("/chat/completions");
                String fallbackPayload = buildChatCompletionsPayload(prompt);

                raw = restClient.post()
                        .uri(chatCompletionsPath)
                        .header("Authorization", "Bearer " + apiKey)
                        .contentType(MediaType.APPLICATION_JSON)
                        .body(fallbackPayload)
                        .retrieve()
                        .body(String.class);
            } catch (Exception fallbackEx) {
                log.error("Goi OpenAI that bai: {}", fallbackEx.getMessage(), fallbackEx);
                return "Khong the ket noi OpenAI de phan tich luc nay. Vui long kiem tra API key/endpoint va thu lai.";
            }
        }

        try {
            JsonNode root = objectMapper.readTree(raw);
            String content = extractResponseText(root);
            if (content == null || content.isBlank()) {
                log.warn("OpenAI tra ve noi dung phan tich rong");
                return "LLM khong tra ve noi dung phan tich.";
            }

            String responseId = root.path("id").asText(null);
            if (responseId == null || responseId.isBlank()) {
                log.info("Nhan response OpenAI thanh cong, api={} responseChars={}",
                        usedResponsesApi ? "responses" : "chat_completions", content.length());
            } else {
                log.info("Nhan response OpenAI thanh cong, api={} responseId={} responseChars={}",
                        usedResponsesApi ? "responses" : "chat_completions", responseId, content.length());
            }
            return content;
        } catch (Exception ex) {
            String rawPreview = raw == null ? "" : raw.substring(0, Math.min(500, raw.length()));
            log.error("Khong the parse response cua LLM. rawPreview={}", rawPreview, ex);
            return "OpenAI da phan hoi nhung khong doc duoc noi dung phan tich.";
        }
    }

    private String buildResponsesPayload(String prompt) {
        return """
                {
                  "model": "%s",
                  "store": true,
                  "instructions": %s,
                  "input": %s,
                  "temperature": 0.1
                }
                """.formatted(properties.llm().model(), quote(SYSTEM_PROMPT), quote(prompt));
    }

    private String buildChatCompletionsPayload(String prompt) {
        return """
                {
                  "model": "%s",
                  "messages": [
                    {"role": "system", "content": %s},
                    {"role": "user", "content": %s}
                  ],
                  "temperature": 0.1
                }
                """.formatted(properties.llm().model(), quote(SYSTEM_PROMPT), quote(prompt));
    }

    private String buildApiPath(String resourcePath) {
        String endpoint = properties.llm().endpoint();
        if (endpoint == null || endpoint.isBlank()) {
            return "/v1" + resourcePath;
        }

        String trimmed = endpoint.trim();
        if (trimmed.endsWith("/")) {
            trimmed = trimmed.substring(0, trimmed.length() - 1);
        }

        if (trimmed.endsWith("/v1")) {
            return resourcePath;
        }
        return "/v1" + resourcePath;
    }

    private String extractResponseText(JsonNode root) {
        String responseText = root.path("output_text").asText(null);
        if (responseText != null && !responseText.isBlank()) {
            return responseText;
        }

        JsonNode output = root.path("output");
        if (output.isArray()) {
            for (JsonNode outputItem : output) {
                JsonNode contentArray = outputItem.path("content");
                if (!contentArray.isArray()) {
                    continue;
                }

                for (JsonNode contentItem : contentArray) {
                    String text = contentItem.path("text").asText(null);
                    if (text != null && !text.isBlank()) {
                        return text;
                    }

                    String outputText = contentItem.path("output_text").asText(null);
                    if (outputText != null && !outputText.isBlank()) {
                        return outputText;
                    }
                }
            }
        }

        JsonNode legacyContent = root.path("choices").path(0).path("message").path("content");
        if (legacyContent.isMissingNode()) {
            return null;
        }
        String legacyText = legacyContent.asText(null);
        if (legacyText == null || legacyText.isBlank()) {
            return null;
        }
        return legacyText;
    }

    private String quote(String value) {
        try {
            return objectMapper.writeValueAsString(value);
        } catch (Exception ex) {
            throw new IllegalStateException("Khong the serialize prompt", ex);
        }
    }
}