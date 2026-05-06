package com.hatrustsoft.alertservice.service;

import com.hatrustsoft.alertservice.config.AlertProperties;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;

@Component
public class AlertScheduler {

    private static final Logger log = LoggerFactory.getLogger(AlertScheduler.class);

    private final AlertPipelineService alertPipelineService;
    private final AlertProperties properties;

    public AlertScheduler(AlertPipelineService alertPipelineService, AlertProperties properties) {
        this.alertPipelineService = alertPipelineService;
        this.properties = properties;
    }

    @Scheduled(cron = "${alert.scheduler.cron:0 */5 * * * *}")
    public void runScheduled() {
        if (!properties.scheduler().enabled()) {
            log.debug("Alert scheduler is disabled.");
            return;
        }
        log.info("Running scheduled alert check ...");
        try {
            alertPipelineService.runOnce(true);
        } catch (Exception ex) {
            log.error("Scheduled alert check failed", ex);
        }
    }
}
