package com.example.appointmentservice.scheduler;

import java.time.LocalDateTime;
import java.time.format.DateTimeFormatter;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;

import com.example.appointmentservice.client.NotificationClient;
import com.example.appointmentservice.client.PaymentClient;
import com.example.appointmentservice.client.SessionClient;
import com.example.appointmentservice.dto.SessionAttendance;
import com.example.appointmentservice.entity.Appointment;
import com.example.appointmentservice.entity.AppointmentStatus;
import com.example.appointmentservice.entity.CancellationReason;
import com.example.appointmentservice.entity.ConsultationType;
import com.example.appointmentservice.repository.AppointmentRepository;

@Component
public class AppointmentDeadlineScheduler {

    private static final Logger LOGGER =
            LoggerFactory.getLogger(AppointmentDeadlineScheduler.class);

    private static final DateTimeFormatter DATE_TIME =
            DateTimeFormatter.ofPattern("dd/MM/yyyy 'à' HH:mm");
    private static final DateTimeFormatter TIME =
            DateTimeFormatter.ofPattern("HH:mm");

    private static final long CONFIRMATION_DEADLINE_HOURS = 1;
    private static final long PAYMENT_REMINDER_HOURS = 1;
    private static final long COMPLETION_GRACE_MINUTES = 30;

    private final AppointmentRepository appointmentRepository;
    private final NotificationClient notificationClient;
    private final PaymentClient paymentClient;
    private final SessionClient sessionClient;

    public AppointmentDeadlineScheduler(
            AppointmentRepository appointmentRepository,
            NotificationClient notificationClient,
            PaymentClient paymentClient,
            SessionClient sessionClient
    ) {
        this.appointmentRepository = appointmentRepository;
        this.notificationClient = notificationClient;
        this.paymentClient = paymentClient;
        this.sessionClient = sessionClient;
    }

    @Scheduled(fixedRate = 5 * 60 * 1000)
    public void enforceDeadlines() {

        LocalDateTime now = LocalDateTime.now();

        for (Appointment appointment : appointmentRepository.findByStatusAndStartTimeBefore(
                AppointmentStatus.PENDING, now.plusHours(CONFIRMATION_DEADLINE_HOURS))) {
            try {
                cancelUnanswered(appointment, now);
            } catch (Exception e) {
                LOGGER.warn("Annulation automatique impossible pour le rendez-vous {}",
                        appointment.getId(), e);
            }
        }

        for (Appointment appointment : appointmentRepository.findByStatusAndStartTimeBetween(
                AppointmentStatus.CONFIRMED, now.minusHours(24), now.plusHours(PAYMENT_REMINDER_HOURS))) {
            try {
                handleUnpaid(appointment, now);
            } catch (Exception e) {
                LOGGER.warn("Vérification du paiement impossible pour le rendez-vous {}",
                        appointment.getId(), e);
            }
        }

        for (Appointment appointment : appointmentRepository.findByStatusAndStartTimeBefore(
                AppointmentStatus.CONFIRMED, now)) {
            try {
                completeIfOver(appointment, now);
            } catch (Exception e) {
                LOGGER.warn("Clôture automatique impossible pour le rendez-vous {}",
                        appointment.getId(), e);
            }
        }
    }

    private void completeIfOver(Appointment appointment, LocalDateTime now) {

        if (appointment.getEndTime() == null || now.isBefore(appointment.getEndTime())) {
            return;
        }

        if (!paymentClient.hasCompletedPayment(appointment.getId())) {
            return;
        }

        if (isRemote(appointment)) {
            SessionAttendance attendance = sessionClient.getAttendance(appointment.getId());
            if (attendance == null || attendance.getPsychologistJoinedAt() == null) {
                cancelForPsychologistAbsence(appointment, now);
                return;
            }
        }

        if (now.isBefore(appointment.getEndTime().plusMinutes(COMPLETION_GRACE_MINUTES))) {
            return;
        }

        appointment.setStatus(AppointmentStatus.COMPLETED);
        appointmentRepository.save(appointment);

        paymentClient.releaseForPsychologist(appointment.getId());

        LOGGER.info("Rendez-vous {} clôturé automatiquement (créneau terminé)",
                appointment.getId());

        notificationClient.sendAboutAppointment(
                appointment.getPatientId(),
                "Séance terminée",
                "Votre séance du " + appointment.getStartTime().format(DATE_TIME)
                        + " est terminée. Vous pouvez laisser un avis sur votre psychologue.",
                "APPOINTMENT",
                "PATIENT",
                appointment.getId()
        );
    }

    private boolean isRemote(Appointment appointment) {
        return appointment.getConsultationType() == ConsultationType.VIDEO
                || appointment.getConsultationType() == ConsultationType.AUDIO;
    }

    private void cancelForPsychologistAbsence(Appointment appointment, LocalDateTime now) {

        appointment.setStatus(AppointmentStatus.CANCELLED);
        appointment.setPsychologistAbsent(true);
        appointment.setCancelledAt(now);
        appointmentRepository.save(appointment);

        paymentClient.refundCompletedPayments(appointment.getId(), appointment.getPatientId());

        LOGGER.info("Rendez-vous {} annulé : le psychologue n'a pas rejoint la consultation",
                appointment.getId());

        String when = appointment.getStartTime().format(DATE_TIME);

        notificationClient.sendAboutAppointment(
                appointment.getPatientId(),
                "Séance non tenue",
                "Votre psychologue n'a pas rejoint la consultation du " + when + ". "
                        + "Votre paiement vous a été intégralement remboursé sur votre solde PsyConnect. "
                        + "Vous pouvez réserver un autre créneau ou signaler ce psychologue.",
                "APPOINTMENT",
                "PATIENT",
                appointment.getId()
        );

        notificationClient.sendAboutAppointment(
                appointment.getPsychologistId(),
                "Séance non tenue",
                "Vous n'avez pas rejoint la consultation du " + when + ". "
                        + "Le patient a été remboursé et ce montant n'entre pas dans vos revenus.",
                "APPOINTMENT",
                "PSYCHOLOGIST",
                appointment.getId()
        );
    }

    private void cancelUnanswered(Appointment appointment, LocalDateTime now) {

        if (appointment.hasPendingModalityChange()) {
            keepInitialModality(appointment);
            return;
        }

        boolean paid = paymentClient.hasCompletedPayment(appointment.getId());

        appointment.setStatus(AppointmentStatus.CANCELLED);
        appointment.setCancellationReason(CancellationReason.PSYCHOLOGIST_NO_RESPONSE);
        appointment.setCancelledAt(now);
        appointmentRepository.save(appointment);

        if (paid) {
            paymentClient.refundCompletedPayments(appointment.getId(), appointment.getPatientId());
        }

        if (appointment.getStartTime().isBefore(now) && !paid) {
            return;
        }

        String when = appointment.getStartTime().format(DATE_TIME);

        notificationClient.sendAboutAppointment(
                appointment.getPatientId(),
                "Rendez-vous annulé",
                "Votre demande de rendez-vous du " + when + " a été annulée : "
                        + "le psychologue ne l'a pas confirmée à temps. "
                        + (paid
                                ? "Votre paiement vous a été intégralement remboursé sur votre solde PsyConnect. "
                                : "")
                        + "Vous pouvez réserver un autre créneau.",
                "APPOINTMENT",
                "PATIENT",
                appointment.getId()
        );

        notificationClient.sendAboutAppointment(
                appointment.getPsychologistId(),
                "Rendez-vous annulé",
                "La demande de rendez-vous du " + when + " a été annulée automatiquement, "
                        + "faute de réponse de votre part au moins 1 heure avant la séance.",
                "APPOINTMENT",
                "PSYCHOLOGIST",
                appointment.getId()
        );
    }

    private void keepInitialModality(Appointment appointment) {

        appointment.revertModalityChange();
        appointmentRepository.save(appointment);

        String when = appointment.getStartTime().format(DATE_TIME);

        notificationClient.sendAboutAppointment(
                appointment.getPatientId(),
                "Changement de modalité non confirmé",
                "Le psychologue n'a pas confirmé la séance au cabinet du " + when
                        + " : elle se fera comme prévu initialement.",
                "APPOINTMENT",
                "PATIENT",
                appointment.getId()
        );

        notificationClient.sendAboutAppointment(
                appointment.getPsychologistId(),
                "Changement de modalité expiré",
                "Faute de réponse, la séance du " + when
                        + " garde sa modalité d'origine.",
                "APPOINTMENT",
                "PSYCHOLOGIST",
                appointment.getId()
        );
    }

    private void handleUnpaid(Appointment appointment, LocalDateTime now) {

        if (paymentClient.hasCompletedPayment(appointment.getId())) {
            return;
        }

        LocalDateTime paymentDeadline = appointment.getEndTime();

        if (!now.isBefore(paymentDeadline)) {
            appointment.setStatus(AppointmentStatus.CANCELLED);
            appointment.setCancellationReason(CancellationReason.UNPAID);
            appointment.setCancelledAt(now);
            appointmentRepository.save(appointment);

            if (now.isAfter(paymentDeadline.plusHours(1))) {
                return;
            }

            String when = appointment.getStartTime().format(DATE_TIME);

            notificationClient.sendAboutAppointment(
                    appointment.getPatientId(),
                    "Rendez-vous annulé",
                    "Votre rendez-vous du " + when + " a été annulé : "
                            + "il n'a pas été payé avant la fin du créneau prévu.",
                    "APPOINTMENT",
                    "PATIENT",
                    appointment.getId()
            );

            notificationClient.sendAboutAppointment(
                    appointment.getPsychologistId(),
                    "Rendez-vous annulé",
                    "Le rendez-vous du " + when + " a été annulé automatiquement : "
                            + "le patient ne l'a pas payé avant la fin du créneau prévu.",
                    "APPOINTMENT",
                    "PSYCHOLOGIST",
                    appointment.getId()
            );
            return;
        }

        if (!Boolean.TRUE.equals(appointment.getPaymentReminderSent())) {
            notificationClient.sendAboutAppointment(
                    appointment.getPatientId(),
                    "Paiement en attente",
                    "Votre rendez-vous du " + appointment.getStartTime().format(DATE_TIME)
                            + " n'est pas encore payé. Réglez-le pour pouvoir rejoindre la consultation. "
                            + "Sans paiement à " + paymentDeadline.format(TIME)
                            + ", il sera annulé.",
                    "PAYMENT",
                    "PATIENT",
                    appointment.getId()
            );
            notificationClient.sendAboutAppointment(
                    appointment.getPsychologistId(),
                    "Paiement en attente",
                    "Le rendez-vous du " + appointment.getStartTime().format(DATE_TIME)
                            + " n'est pas encore payé par votre patient. "
                            + "La consultation sera accessible dès le paiement.",
                    "PAYMENT",
                    "PSYCHOLOGIST",
                    appointment.getId()
            );
            appointment.setPaymentReminderSent(true);
            appointmentRepository.save(appointment);
        }
    }
}
