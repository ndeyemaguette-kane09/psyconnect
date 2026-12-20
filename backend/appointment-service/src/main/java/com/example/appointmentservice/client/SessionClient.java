package com.example.appointmentservice.client;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpEntity;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpMethod;
import org.springframework.stereotype.Component;
import org.springframework.web.client.RestTemplate;

import com.example.appointmentservice.dto.SessionAttendance;
import com.example.appointmentservice.security.ServiceTokenProvider;

import io.github.resilience4j.circuitbreaker.annotation.CircuitBreaker;
import io.github.resilience4j.retry.annotation.Retry;

@Component
public class SessionClient {

    private final RestTemplate restTemplate;
    private final String sessionServiceUrl;
    private final ServiceTokenProvider serviceTokenProvider;

    public SessionClient(
            RestTemplate restTemplate,
            @Value("${services.session.url}") String sessionServiceUrl,
            ServiceTokenProvider serviceTokenProvider
    ) {
        this.restTemplate = restTemplate;
        this.sessionServiceUrl = sessionServiceUrl;
        this.serviceTokenProvider = serviceTokenProvider;
    }

    @CircuitBreaker(name = "sessionService")
    @Retry(name = "sessionService")
    public SessionAttendance getAttendance(Long appointmentId) {

        HttpHeaders headers = new HttpHeaders();
        headers.set("Authorization", serviceTokenProvider.authorizationHeader());

        return restTemplate.exchange(
                sessionServiceUrl + "/sessions/appointment/" + appointmentId + "/attendance",
                HttpMethod.GET,
                new HttpEntity<>(headers),
                SessionAttendance.class
        ).getBody();
    }
}
