package com.example.authservice.client;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpEntity;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpMethod;
import org.springframework.stereotype.Component;
import org.springframework.web.client.RestClientException;
import org.springframework.web.client.RestTemplate;

import com.example.authservice.security.ServiceTokenProvider;

@Component
public class UserServiceClient {

    private static final Logger LOGGER = LoggerFactory.getLogger(UserServiceClient.class);

    private final RestTemplate restTemplate;
    private final String userServiceUrl;
    private final ServiceTokenProvider serviceTokenProvider;

    public UserServiceClient(
            RestTemplate restTemplate,
            @Value("${services.user.url}") String userServiceUrl,
            ServiceTokenProvider serviceTokenProvider
    ) {
        this.restTemplate = restTemplate;
        this.userServiceUrl = userServiceUrl;
        this.serviceTokenProvider = serviceTokenProvider;
    }

    public void withdrawPsychologist(Long authUserId) {

        HttpHeaders headers = new HttpHeaders();
        headers.set("Authorization", serviceTokenProvider.authorizationHeader());

        try {
            restTemplate.exchange(
                    userServiceUrl + "/psychologists/by-auth-user/" + authUserId + "/withdraw",
                    HttpMethod.POST,
                    new HttpEntity<>(headers),
                    Void.class
            );
        } catch (RestClientException ex) {
            LOGGER.error("Séances du psychologue (compte {}) non annulées : user-service indisponible.",
                    authUserId, ex);
        }
    }
}
