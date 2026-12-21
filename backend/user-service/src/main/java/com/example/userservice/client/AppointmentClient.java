package com.example.userservice.client;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpEntity;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpMethod;
import org.springframework.stereotype.Component;
import org.springframework.web.client.RestTemplate;

import com.example.userservice.security.ServiceTokenProvider;

import io.github.resilience4j.circuitbreaker.annotation.CircuitBreaker;
import io.github.resilience4j.retry.annotation.Retry;

@Component
public class AppointmentClient {

    private static final Logger LOGGER = LoggerFactory.getLogger(AppointmentClient.class);

    private final RestTemplate restTemplate;
    private final String appointmentServiceUrl;
    private final ServiceTokenProvider serviceTokenProvider;

    public AppointmentClient(
            RestTemplate restTemplate,
            @Value("${services.appointment.url}") String appointmentServiceUrl,
            ServiceTokenProvider serviceTokenProvider
    ) {
        this.restTemplate = restTemplate;
        this.appointmentServiceUrl = appointmentServiceUrl;
        this.serviceTokenProvider = serviceTokenProvider;
    }

    @CircuitBreaker(name = "appointmentService")
    @Retry(name = "appointmentService", fallbackMethod = "fallbackHasAppointment")
    public boolean hasAppointmentBetween(Long psychologistId, Long patientId) {

        HttpHeaders headers = new HttpHeaders();
        headers.set("Authorization", serviceTokenProvider.authorizationHeader());

        Boolean result = restTemplate.exchange(
                appointmentServiceUrl + "/appointments/exists/between"
                        + "?psychologistId=" + psychologistId
                        + "&patientId=" + patientId,
                HttpMethod.GET,
                new HttpEntity<>(headers),
                Boolean.class
        ).getBody();

        return Boolean.TRUE.equals(result);
    }

    private boolean fallbackHasAppointment(Long psychologistId, Long patientId, Throwable t) {
        return false;
    }

    @CircuitBreaker(name = "appointmentService")
    @Retry(name = "appointmentService", fallbackMethod = "fallbackHasCompletedAppointment")
    public boolean hasCompletedAppointmentBetween(Long psychologistId, Long patientId) {

        HttpHeaders headers = new HttpHeaders();
        headers.set("Authorization", serviceTokenProvider.authorizationHeader());

        Boolean result = restTemplate.exchange(
                appointmentServiceUrl + "/appointments/exists/between"
                        + "?psychologistId=" + psychologistId
                        + "&patientId=" + patientId
                        + "&requireCompleted=true",
                HttpMethod.GET,
                new HttpEntity<>(headers),
                Boolean.class
        ).getBody();

        return Boolean.TRUE.equals(result);
    }

    private boolean fallbackHasCompletedAppointment(Long psychologistId, Long patientId, Throwable t) {
        return false;
    }

    @CircuitBreaker(name = "appointmentService")
    @Retry(name = "appointmentService", fallbackMethod = "fallbackHasAcceptedAppointment")
    public boolean hasAcceptedAppointmentBetween(Long psychologistId, Long patientId) {

        HttpHeaders headers = new HttpHeaders();
        headers.set("Authorization", serviceTokenProvider.authorizationHeader());

        Boolean result = restTemplate.exchange(
                appointmentServiceUrl + "/appointments/exists/between"
                        + "?psychologistId=" + psychologistId
                        + "&patientId=" + patientId
                        + "&requireAccepted=true",
                HttpMethod.GET,
                new HttpEntity<>(headers),
                Boolean.class
        ).getBody();

        return Boolean.TRUE.equals(result);
    }

    private boolean fallbackHasAcceptedAppointment(Long psychologistId, Long patientId, Throwable t) {
        return false;
    }

    @CircuitBreaker(name = "appointmentService")
    @Retry(name = "appointmentService", fallbackMethod = "fallbackWithdraw")
    public void withdrawPsychologist(Long psychologistId) {

        HttpHeaders headers = new HttpHeaders();
        headers.set("Authorization", serviceTokenProvider.authorizationHeader());

        restTemplate.exchange(
                appointmentServiceUrl + "/appointments/psychologist/" + psychologistId + "/withdraw",
                HttpMethod.POST,
                new HttpEntity<>(headers),
                Integer.class
        );
    }

    private void fallbackWithdraw(Long psychologistId, Throwable t) {
        LOGGER.error("Séances du psychologue {} non annulées : appointment-service indisponible.",
                psychologistId, t);
    }
}
