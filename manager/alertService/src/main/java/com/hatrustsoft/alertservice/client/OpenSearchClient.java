package com.hatrustsoft.alertservice.client;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.hatrustsoft.alertservice.config.AlertProperties;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Component;
import org.springframework.web.client.RestClient;

@Component
public class OpenSearchClient {
    private static final Logger log = LoggerFactory.getLogger(OpenSearchClient.class);

    private final RestClient restClient;
    private final ObjectMapper objectMapper;
    private final AlertProperties properties;

    public OpenSearchClient(RestClient.Builder builder, ObjectMapper objectMapper, AlertProperties properties) {
        this.restClient = builder
                .baseUrl(properties.openSearch().baseUrl())
                .build();
        this.objectMapper = objectMapper;
        this.properties = properties;
    }

    public JsonNode collectErrorWarnLogs() {
        String indexPattern = properties.openSearch().indexPattern();
        String lookback = properties.openSearch().lookbackWindow();
        String url = "/" + indexPattern + "/_search";

        String query = """
                {
                  "query": {
                    "bool": {
                      "must": [
                        {"terms": {"level.keyword": ["ERROR", "WARN"]}}
                      ],
                      "filter": [
                        {"range": {"@timestamp": {"gte": "now-%s"}}}
                      ]
                    }
                  },
                  "size": 50,
                  "sort": [{"@timestamp": {"order": "desc"}}]
                }
                """.formatted(lookback);

        String raw = restClient.post()
                .uri(url)
                .header("Content-Type", "application/json")
                .body(query)
                .retrieve()
                .body(String.class);

        try {
            return objectMapper.readTree(raw);
        } catch (Exception ex) {
            throw new IllegalStateException("Cannot parse OpenSearch response", ex);
        }
    }
}
