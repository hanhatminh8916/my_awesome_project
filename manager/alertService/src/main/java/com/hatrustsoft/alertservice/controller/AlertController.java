package com.hatrustsoft.alertservice.controller;

import com.hatrustsoft.alertservice.service.AlertPipelineService;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import java.util.Map;

@RestController
@RequestMapping("/api/v1/alerts")
public class AlertController {

    private final AlertPipelineService alertPipelineService;

    public AlertController(AlertPipelineService alertPipelineService) {
        this.alertPipelineService = alertPipelineService;
    }

    @PostMapping("/run")
    public ResponseEntity<Map<String, String>> run(@RequestParam(required = false, defaultValue = "false") Boolean sendEmail) {
        String analysis = alertPipelineService.runOnce(sendEmail);
        return ResponseEntity.ok(Map.of("status", "ok", "analysis", analysis));
    }

    @GetMapping("/health")
    public ResponseEntity<Map<String, String>> health() {
        return ResponseEntity.ok(Map.of("status", "up"));
    }
}
