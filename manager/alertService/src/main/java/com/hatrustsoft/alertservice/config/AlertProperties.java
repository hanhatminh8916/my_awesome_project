package com.hatrustsoft.alertservice.config;

import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.boot.context.properties.bind.ConstructorBinding;

import java.util.List;

@ConfigurationProperties("alert")
public record AlertProperties(
        Prometheus prometheus,
        OpenSearch openSearch,
        Llm llm,
        Mail mail,
        Scheduler scheduler
) {

    public record Prometheus(String baseUrl, List<String> queries) {}

    public record OpenSearch(String baseUrl, String indexPattern, String lookbackWindow) {}

    public record Llm(String provider, String model, String apiKey, String endpoint, int timeoutMs) {}

    public record Mail(String from, String to, String subjectPrefix) {}

    public record Scheduler(boolean enabled) {}
}
