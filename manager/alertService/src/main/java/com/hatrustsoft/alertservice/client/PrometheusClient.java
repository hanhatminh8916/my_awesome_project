package com.hatrustsoft.alertservice.client;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.hatrustsoft.alertservice.config.AlertProperties;
import org.springframework.stereotype.Component;
import org.springframework.web.client.RestClient;

import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

@Component
public class PrometheusClient {
    private final RestClient restClient;
    private final ObjectMapper objectMapper;
    private final AlertProperties properties;

    public PrometheusClient(RestClient.Builder builder, ObjectMapper objectMapper, AlertProperties properties) {
        this.restClient = builder
                .baseUrl(properties.prometheus().baseUrl())
                .build();
        this.objectMapper = objectMapper;
        this.properties = properties;
    }

    public Map<String, JsonNode> collectQueries() {
        List<String> queries = properties.prometheus().queries();
        Map<String, JsonNode> results = new LinkedHashMap<>();

        for (String query : queries) {
            String raw = restClient.get()
                    .uri("/api/v1/query?query={query}", query)
                    .retrieve()
                    .body(String.class);
            try {
                results.put(query, objectMapper.readTree(raw));
            } catch (Exception ex) {
                throw new IllegalStateException("Cannot parse Prometheus response for query: " + query, ex);
            }
        }
        return results;
    }
}