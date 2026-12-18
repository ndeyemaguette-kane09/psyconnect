package com.example.authservice.service;

import java.time.Duration;
import java.time.Instant;
import java.util.ArrayDeque;
import java.util.Deque;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;

import org.springframework.stereotype.Component;

@Component
public class LoginAttemptThrottle {

    private static final int MAX_FAILURES = 5;
    private static final Duration WINDOW = Duration.ofMinutes(15);
    private static final int MAX_TRACKED_EMAILS = 10_000;

    private final Map<String, Deque<Instant>> failures = new ConcurrentHashMap<>();

    public boolean isBlocked(String email) {
        Deque<Instant> attempts = failures.get(key(email));
        if (attempts == null) {
            return false;
        }
        synchronized (attempts) {
            dropExpired(attempts);
            return attempts.size() >= MAX_FAILURES;
        }
    }

    public void recordFailure(String email) {
        if (failures.size() > MAX_TRACKED_EMAILS) {
            purge();
        }
        Deque<Instant> attempts =
                failures.computeIfAbsent(key(email), k -> new ArrayDeque<>());
        synchronized (attempts) {
            dropExpired(attempts);
            attempts.addLast(Instant.now());
        }
    }

    public void reset(String email) {
        failures.remove(key(email));
    }

    private String key(String email) {
        return email == null ? "" : email.trim().toLowerCase(Locale.ROOT);
    }

    private void dropExpired(Deque<Instant> attempts) {
        Instant cutoff = Instant.now().minus(WINDOW);
        while (!attempts.isEmpty() && attempts.peekFirst().isBefore(cutoff)) {
            attempts.pollFirst();
        }
    }

    private void purge() {
        failures.entrySet().removeIf(entry -> {
            Deque<Instant> attempts = entry.getValue();
            synchronized (attempts) {
                dropExpired(attempts);
                return attempts.isEmpty();
            }
        });
    }
}
