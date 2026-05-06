package com.hatrustsoft.alertservice.service;

import com.hatrustsoft.alertservice.config.AlertProperties;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.mail.SimpleMailMessage;
import org.springframework.mail.javamail.JavaMailSender;
import org.springframework.stereotype.Component;

@Component
public class NotificationService {

    private static final Logger log = LoggerFactory.getLogger(NotificationService.class);

    private final JavaMailSender mailSender;
    private final AlertProperties properties;

    public NotificationService(JavaMailSender mailSender, AlertProperties properties) {
        this.mailSender = mailSender;
        this.properties = properties;
    }

    public void sendAlert(String content) {
        String from = properties.mail().from();
        String to = properties.mail().to();
        String subjectPrefix = properties.mail().subjectPrefix();

        SimpleMailMessage message = new SimpleMailMessage();
        message.setFrom(from);
        message.setTo(to);
        message.setSubject(subjectPrefix + " He thong phat hien bat thuong");
        message.setText(content);

        try {
            mailSender.send(message);
            log.info("Alert email sent to {} from {}", to, from);
        } catch (Exception ex) {
            log.error("Failed to send alert email", ex);
            throw new RuntimeException("Failed to send alert email", ex);
        }
    }
}
