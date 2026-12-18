package com.example.authservice.exception;

public class TooManyLoginAttemptsException extends RuntimeException {
    public TooManyLoginAttemptsException() {
        super("Trop de tentatives de connexion. Réessayez dans 15 minutes.");
    }
}
