package com.example.appointmentservice.service.impl;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.*;
import static org.mockito.Mockito.*;

import java.time.LocalDateTime;
import java.util.Collection;
import java.util.List;
import java.util.Optional;

import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.InjectMocks;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.core.context.SecurityContextHolder;

import com.example.appointmentservice.client.NotificationClient;
import com.example.appointmentservice.client.PaymentClient;
import com.example.appointmentservice.dto.AppointmentResponse;
import com.example.appointmentservice.dto.CreateAppointmentRequest;
import com.example.appointmentservice.entity.Appointment;
import com.example.appointmentservice.entity.AppointmentStatus;
import com.example.appointmentservice.exception.ForbiddenOperationException;
import com.example.appointmentservice.entity.ConsultationType;
import com.example.appointmentservice.repository.AppointmentRepository;
import com.example.appointmentservice.service.OwnershipResolver;

@ExtendWith(MockitoExtension.class)
class AppointmentServiceImplTest {

    @Mock AppointmentRepository appointmentRepository;
    @Mock NotificationClient     notificationClient;
    @Mock OwnershipResolver      ownershipResolver;
    @Mock PaymentClient          paymentClient;

    @InjectMocks AppointmentServiceImpl service;

    // Le patient fictif utilisé dans tous les tests
    private static final Long PATIENT_ID      = 1L;
    private static final Long PSYCHOLOGIST_ID = 2L;

    @BeforeEach
    void authenticateAsPatient() {
        var auth = new UsernamePasswordAuthenticationToken(
                String.valueOf(PATIENT_ID),
                null,
                List.of(new SimpleGrantedAuthority("ROLE_PATIENT"))
        );
        SecurityContextHolder.getContext().setAuthentication(auth);
    }

    @AfterEach
    void clearSecurityContext() {
        SecurityContextHolder.clearContext();
    }

    // --- Helpers ---

    private CreateAppointmentRequest buildRequest() {
        LocalDateTime start = LocalDateTime.now().plusDays(1);
        CreateAppointmentRequest req = new CreateAppointmentRequest();
        req.setPatientId(PATIENT_ID);
        req.setPsychologistId(PSYCHOLOGIST_ID);
        req.setStartTime(start);
        req.setEndTime(start.plusHours(1));
        req.setConsultationType(ConsultationType.VIDEO);
        return req;
    }

    // --- Tests double-réservation psy ---

    @Test
    @DisplayName("Créneau psy occupé (RDV actif) -> exception")
    void createAppointment_whenPsychologistSlotTaken_throwsException() {
        when(ownershipResolver.resolveOwnPatientId()).thenReturn(PATIENT_ID);
        when(ownershipResolver.isPsychologistVerified(PSYCHOLOGIST_ID)).thenReturn(true);

        // Le psy a déjà un RDV actif sur ce créneau
        when(appointmentRepository
                .existsByPsychologistIdAndStartTimeLessThanAndEndTimeGreaterThanAndStatusIn(
                        eq(PSYCHOLOGIST_ID), any(), any(), anyCollection()))
                .thenReturn(true);

        RuntimeException ex = assertThrows(RuntimeException.class,
                () -> service.createAppointment(buildRequest()));

        assertTrue(ex.getMessage().contains("psychologue"));
    }

    @Test
    @DisplayName("Créneau psy libre -> pas d'exception levée pour le psy")
    void createAppointment_whenPsychologistSlotFree_proceedsToPatientCheck() {
        when(ownershipResolver.resolveOwnPatientId()).thenReturn(PATIENT_ID);
        when(ownershipResolver.isPsychologistVerified(PSYCHOLOGIST_ID)).thenReturn(true);

        // Psy libre, patient occupé -> l'exception doit parler du patient
        when(appointmentRepository
                .existsByPsychologistIdAndStartTimeLessThanAndEndTimeGreaterThanAndStatusIn(
                        anyLong(), any(), any(), anyCollection()))
                .thenReturn(false);

        when(appointmentRepository
                .existsByPatientIdAndStartTimeLessThanAndEndTimeGreaterThanAndStatusIn(
                        anyLong(), any(), any(), anyCollection()))
                .thenReturn(true);

        RuntimeException ex = assertThrows(RuntimeException.class,
                () -> service.createAppointment(buildRequest()));

        assertTrue(ex.getMessage().toLowerCase().contains("vous avez déjà"));
    }

    // --- Tests double-réservation patient ---

    @Test
    @DisplayName("Patient a déjà un RDV actif sur ce créneau -> exception")
    void createAppointment_whenPatientSlotTaken_throwsException() {
        when(ownershipResolver.resolveOwnPatientId()).thenReturn(PATIENT_ID);
        when(ownershipResolver.isPsychologistVerified(PSYCHOLOGIST_ID)).thenReturn(true);

        when(appointmentRepository
                .existsByPsychologistIdAndStartTimeLessThanAndEndTimeGreaterThanAndStatusIn(
                        anyLong(), any(), any(), anyCollection()))
                .thenReturn(false);

        when(appointmentRepository
                .existsByPatientIdAndStartTimeLessThanAndEndTimeGreaterThanAndStatusIn(
                        eq(PATIENT_ID), any(), any(), anyCollection()))
                .thenReturn(true);

        RuntimeException ex = assertThrows(RuntimeException.class,
                () -> service.createAppointment(buildRequest()));

        assertTrue(ex.getMessage().contains("Vous avez déjà"));
    }

    @Test
    @DisplayName("Créneau libre pour les deux -> RDV créé avec succès")
    void createAppointment_whenNoConflict_createsAppointment() {
        when(ownershipResolver.resolveOwnPatientId()).thenReturn(PATIENT_ID);
        when(ownershipResolver.isPsychologistVerified(PSYCHOLOGIST_ID)).thenReturn(true);

        when(appointmentRepository
                .existsByPsychologistIdAndStartTimeLessThanAndEndTimeGreaterThanAndStatusIn(
                        anyLong(), any(), any(), anyCollection()))
                .thenReturn(false);

        when(appointmentRepository
                .existsByPatientIdAndStartTimeLessThanAndEndTimeGreaterThanAndStatusIn(
                        anyLong(), any(), any(), anyCollection()))
                .thenReturn(false);

        // Mock save : renvoie un Appointment factice
        var saved = new com.example.appointmentservice.entity.Appointment();
        saved.setId(99L);
        saved.setPatientId(PATIENT_ID);
        saved.setPsychologistId(PSYCHOLOGIST_ID);
        saved.setStartTime(LocalDateTime.now().plusDays(1));
        saved.setEndTime(LocalDateTime.now().plusDays(1).plusHours(1));
        saved.setConsultationType(ConsultationType.VIDEO);
        saved.setStatus(AppointmentStatus.PENDING);
        when(appointmentRepository.save(any())).thenReturn(saved);

        // Pas besoin de vérifier le résultat en détail : si aucune exception
        // n'est levée, la règle métier est respectée
        AppointmentResponse response = service.createAppointment(buildRequest());

        assertNotNull(response);
        assertEquals(AppointmentStatus.PENDING, response.getStatus());
        verify(appointmentRepository).save(any());
    }

    // --- Validation basique ---

    @Test
    @DisplayName("Date de fin avant date de début -> exception")
    void createAppointment_whenEndBeforeStart_throwsException() {
        when(ownershipResolver.resolveOwnPatientId()).thenReturn(PATIENT_ID);

        CreateAppointmentRequest req = buildRequest();
        req.setEndTime(req.getStartTime().minusHours(1)); // fin avant début

        assertThrows(RuntimeException.class, () -> service.createAppointment(req));
    }

    @Test
    @DisplayName("Créneau dans le passé -> exception")
    void createAppointment_whenStartInPast_throwsException() {
        when(ownershipResolver.resolveOwnPatientId()).thenReturn(PATIENT_ID);

        CreateAppointmentRequest req = buildRequest();
        req.setStartTime(LocalDateTime.now().minusDays(1));
        req.setEndTime(LocalDateTime.now().minusHours(23));

        assertThrows(RuntimeException.class, () -> service.createAppointment(req));
    }

    // --- Refus d'un rendez-vous par le psychologue ---

    private void authenticateAsPsychologist() {
        var auth = new UsernamePasswordAuthenticationToken(
                String.valueOf(PSYCHOLOGIST_ID),
                null,
                List.of(new SimpleGrantedAuthority("ROLE_PSYCHOLOGIST"))
        );
        SecurityContextHolder.getContext().setAuthentication(auth);
        when(ownershipResolver.resolveOwnPsychologistId()).thenReturn(PSYCHOLOGIST_ID);
    }

    private Appointment appointmentWithStatus(AppointmentStatus status) {
        Appointment appointment = new Appointment();
        appointment.setId(10L);
        appointment.setPatientId(PATIENT_ID);
        appointment.setPsychologistId(PSYCHOLOGIST_ID);
        appointment.setStartTime(LocalDateTime.now().plusDays(1));
        appointment.setEndTime(LocalDateTime.now().plusDays(1).plusHours(1));
        appointment.setConsultationType(ConsultationType.VIDEO);
        appointment.setStatus(status);
        return appointment;
    }

    @Test
    @DisplayName("Refus d'un rendez-vous déjà confirmé -> interdit")
    void updateStatus_rejectConfirmedAppointment_throwsForbidden() {
        authenticateAsPsychologist();
        when(appointmentRepository.findById(10L))
                .thenReturn(Optional.of(appointmentWithStatus(AppointmentStatus.CONFIRMED)));

        assertThrows(ForbiddenOperationException.class,
                () -> service.updateAppointmentStatus(10L, "REJECTED"));

        verify(appointmentRepository, never()).save(any());
        verify(paymentClient, never()).refundAsService(anyLong(), anyLong());
    }

    @Test
    @DisplayName("Refus d'un nouveau créneau déjà payé -> patient remboursé")
    void updateStatus_rejectPaidPendingAppointment_refundsPatient() {
        authenticateAsPsychologist();
        Appointment appointment = appointmentWithStatus(AppointmentStatus.PENDING);
        when(appointmentRepository.findById(10L)).thenReturn(Optional.of(appointment));
        when(appointmentRepository.save(any())).thenAnswer(inv -> inv.getArgument(0));
        when(paymentClient.hasCompletedPayment(10L)).thenReturn(true);

        service.updateAppointmentStatus(10L, "REJECTED");

        assertEquals(AppointmentStatus.REJECTED, appointment.getStatus());
        verify(paymentClient).refundAsService(10L, PATIENT_ID);
    }

    @Test
    @DisplayName("Séance terminée remise en attente par le patient -> interdit")
    void updateStatus_completedBackToPending_throwsForbidden() {
        when(ownershipResolver.resolveOwnPatientId()).thenReturn(PATIENT_ID);
        when(appointmentRepository.findById(10L))
                .thenReturn(Optional.of(appointmentWithStatus(AppointmentStatus.COMPLETED)));

        assertThrows(ForbiddenOperationException.class,
                () -> service.updateAppointmentStatus(10L, "PENDING"));

        verify(appointmentRepository, never()).save(any());
    }

    @Test
    @DisplayName("Annulation d'une séance déjà terminée -> interdit, aucun remboursement")
    void updateStatus_cancelCompletedAppointment_throwsForbidden() {
        when(ownershipResolver.resolveOwnPatientId()).thenReturn(PATIENT_ID);
        when(appointmentRepository.findById(10L))
                .thenReturn(Optional.of(appointmentWithStatus(AppointmentStatus.COMPLETED)));

        assertThrows(ForbiddenOperationException.class,
                () -> service.updateAppointmentStatus(10L, "CANCELLED"));

        verify(appointmentRepository, never()).save(any());
        verify(paymentClient, never()).refundCompletedPayments(anyLong(), anyLong());
    }

    @Test
    @DisplayName("Psychologue retiré -> séances à venir annulées, séances payées remboursées")
    void withdrawPsychologist_cancelsUpcomingAndRefundsPaid() {
        SecurityContextHolder.getContext().setAuthentication(
                new UsernamePasswordAuthenticationToken(
                        "user-service", null, List.of(new SimpleGrantedAuthority("ROLE_SERVICE"))));

        Appointment paid = appointmentWithStatus(AppointmentStatus.CONFIRMED);
        Appointment pending = appointmentWithStatus(AppointmentStatus.PENDING);
        pending.setId(11L);

        when(appointmentRepository.findByPsychologistIdAndStatusIn(eq(PSYCHOLOGIST_ID), anyCollection()))
                .thenReturn(List.of(paid, pending));
        when(paymentClient.hasCompletedPayment(10L)).thenReturn(true);
        when(paymentClient.hasCompletedPayment(11L)).thenReturn(false);

        int cancelled = service.withdrawPsychologist(PSYCHOLOGIST_ID);

        assertEquals(2, cancelled);
        assertEquals(AppointmentStatus.CANCELLED, paid.getStatus());
        assertEquals(AppointmentStatus.CANCELLED, pending.getStatus());
        assertTrue(paid.getPsychologistWithdrawn());
        verify(paymentClient).refundAsService(10L, PATIENT_ID);
        verify(paymentClient, never()).refundAsService(eq(11L), anyLong());
        verify(notificationClient, times(2)).sendAboutAppointment(
                eq(PATIENT_ID), any(), any(), eq("APPOINTMENT"), eq("PATIENT"), anyLong());
    }
}
