package com.example.paymentservice.service.impl;

import java.math.BigDecimal;
import java.time.Duration;
import java.time.LocalDateTime;
import java.time.YearMonth;
import java.util.Comparator;
import java.util.List;
import java.util.UUID;
import java.util.stream.Collectors;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.example.paymentservice.client.AppointmentClient;
import com.example.paymentservice.client.NotificationClient;
import com.example.paymentservice.client.WalletClient;
import com.example.paymentservice.dto.AppointmentSummary;
import com.example.paymentservice.dto.CreatePaymentRequest;
import com.example.paymentservice.dto.PaymentResponse;
import com.example.paymentservice.dto.PaymentTransactionDto;
import com.example.paymentservice.dto.PsychologistRevenueResponse;
import com.example.paymentservice.dto.PsychologistWalletResponse;
import com.example.paymentservice.dto.WithdrawalResponse;
import com.example.paymentservice.entity.Payment;
import com.example.paymentservice.entity.PaymentMethod;
import com.example.paymentservice.entity.PaymentStatus;
import com.example.paymentservice.entity.PlatformSettings;
import com.example.paymentservice.entity.PsychologistWithdrawal;
import com.example.paymentservice.entity.WalletOperation;
import com.example.paymentservice.exception.ForbiddenOperationException;
import com.example.paymentservice.exception.InsufficientBalanceException;
import com.example.paymentservice.exception.ResourceNotFoundException;
import com.example.paymentservice.repository.PaymentRepository;
import com.example.paymentservice.repository.PlatformSettingsRepository;
import com.example.paymentservice.repository.PsychologistWithdrawalRepository;
import com.example.paymentservice.security.SecurityUtils;
import com.example.paymentservice.service.OwnershipResolver;
import com.example.paymentservice.service.PaymentService;
import com.example.paymentservice.service.WalletOutbox;

@Service
public class PaymentServiceImpl implements PaymentService {

    private static final Logger LOGGER = LoggerFactory.getLogger(PaymentServiceImpl.class);

    // Même identifiant fixe que dans AdminController, une seule ligne de réglages
    private static final Long SETTINGS_ID = 1L;

    private final PaymentRepository paymentRepository;
    private final PlatformSettingsRepository platformSettingsRepository;
    private final PsychologistWithdrawalRepository withdrawalRepository;
    private final AppointmentClient appointmentClient;
    private final NotificationClient notificationClient;
    private final OwnershipResolver ownershipResolver;
    private final WalletClient walletClient;
    private final WalletOutbox walletOutbox;

    public PaymentServiceImpl(
            PaymentRepository paymentRepository,
            PlatformSettingsRepository platformSettingsRepository,
            PsychologistWithdrawalRepository withdrawalRepository,
            AppointmentClient appointmentClient,
            NotificationClient notificationClient,
            OwnershipResolver ownershipResolver,
            WalletClient walletClient,
            WalletOutbox walletOutbox
    ) {
        this.paymentRepository = paymentRepository;
        this.platformSettingsRepository = platformSettingsRepository;
        this.withdrawalRepository = withdrawalRepository;
        this.appointmentClient = appointmentClient;
        this.notificationClient = notificationClient;
        this.ownershipResolver = ownershipResolver;
        this.walletClient = walletClient;
        this.walletOutbox = walletOutbox;
    }

    private void checkParticipant(AppointmentSummary appointment) {

        if (SecurityUtils.hasRole("PATIENT")
                && ownershipResolver.resolveOwnPatientId().equals(appointment.getPatientId())) {
            return;
        }

        if (SecurityUtils.hasRole("PSYCHOLOGIST")
                && ownershipResolver.resolveOwnPsychologistId().equals(appointment.getPsychologistId())) {
            return;
        }

        throw new ForbiddenOperationException(
                "Ce paiement ne concerne pas un rendez-vous qui vous appartient"
        );
    }

    @Override
    public PaymentResponse createPayment(CreatePaymentRequest request) {

        // appointment-service refait ses propres controles, mais on veut le
        // statut/patientId/psychologistId pour valider le paiement ici
        AppointmentSummary appointment = appointmentClient.getAppointmentById(request.getAppointmentId());

        if (!SecurityUtils.hasRole("PATIENT")
                || !ownershipResolver.resolveOwnPatientId().equals(appointment.getPatientId())) {
            throw new ForbiddenOperationException(
                    "Vous ne pouvez payer que vos propres rendez-vous"
            );
        }

        if ("CANCELLED".equals(appointment.getStatus()) || "REJECTED".equals(appointment.getStatus())) {
            throw new RuntimeException(
                    "Ce rendez-vous n'est plus payable (annulé ou refusé)"
            );
        }

        // Seuls les RDV déjà confirmés sont payables
        if (!"CONFIRMED".equals(appointment.getStatus())) {
            throw new RuntimeException(
                    "Ce rendez-vous doit d'abord être confirmé par le "
                            + "psychologue avant de pouvoir être payé"
            );
        }

        // Bloque si un paiement existe déjà pour ce rendez-vous
        boolean alreadyPaid = paymentRepository.findByAppointmentId(appointment.getId())
                .stream()
                .anyMatch(p -> p.getStatus() == PaymentStatus.COMPLETED
                        || p.getStatus() == PaymentStatus.PENDING);
        if (alreadyPaid) {
            throw new RuntimeException(
                    "Ce rendez-vous a déjà été payé."
            );
        }

        // Débite le solde, échoue si insuffisant
        BigDecimal amount = ownershipResolver.getConsultationPrice(appointment.getPsychologistId());
        if (amount == null || amount.compareTo(BigDecimal.ZERO) <= 0) {
            throw new RuntimeException(
                    "Le tarif de ce psychologue n'est pas renseigné : paiement impossible pour le moment"
            );
        }

        // saga : PENDING -> débit -> COMPLETED, sinon débit annulé via WalletOutbox
        String operationKey = "pay-" + UUID.randomUUID();

        Payment payment = new Payment();
        payment.setAppointmentId(appointment.getId());
        payment.setAmount(amount);
        payment.setMethod(PaymentMethod.WALLET);
        payment.setStatus(PaymentStatus.PENDING);
        payment.setTransactionReference("SIM-" + UUID.randomUUID());
        payment.setWalletOperationKey(operationKey);
        // copiés depuis le RDV pour ne pas rappeler appointment-service ensuite
        payment.setPsychologistId(appointment.getPsychologistId());
        payment.setPatientId(appointment.getPatientId());
        payment.setAppointmentStartTime(appointment.getStartTime());
        payment.setAwaitingSession(true);

        Payment pendingPayment = paymentRepository.save(payment);

        try {
            walletClient.debit(appointment.getPatientId(), amount.doubleValue(), operationKey);
        } catch (InsufficientBalanceException ex) {
            pendingPayment.setStatus(PaymentStatus.FAILED);
            paymentRepository.save(pendingPayment);
            throw ex;
        } catch (RuntimeException ex) {
            // on ne sait pas si le débit a été appliqué : on l'annule dans tous les cas
            WalletOperation reversal = walletOutbox.failAndScheduleReversal(pendingPayment);
            walletOutbox.tryProcess(reversal);
            throw ex;
        }

        pendingPayment.setStatus(PaymentStatus.COMPLETED);
        Payment savedPayment = paymentRepository.save(pendingPayment);

        // non bloquant : un échec de notification n'annule pas le paiement
        try {
            sendPaymentNotification(appointment);
        } catch (Exception notifEx) {
            LOGGER.warn(
                    "Notification de paiement non envoyée pour RDV {} : {}",
                    appointment.getId(), notifEx.getMessage()
            );
        }

        return mapToResponse(savedPayment);
    }

    @Override
    public PaymentResponse getPaymentById(Long id) {

        Payment payment = paymentRepository.findById(id)
                .orElseThrow(() -> new ResourceNotFoundException(
                        "Paiement non trouvé"
                ));

        AppointmentSummary appointment = appointmentClient.getAppointmentById(payment.getAppointmentId());

        checkParticipant(appointment);

        return mapToResponse(payment);
    }

    @Override
    public List<PaymentResponse> getPaymentsByAppointmentId(Long appointmentId) {

        AppointmentSummary appointment = appointmentClient.getAppointmentById(appointmentId);

        if (!SecurityUtils.hasRole("SERVICE")) {
            checkParticipant(appointment);
        }

        return paymentRepository.findByAppointmentId(appointmentId)
                .stream()
                .map(this::mapToResponse)
                .collect(Collectors.toList());
    }

    // revenu brut et net d'un psy, total et du mois en cours
    @Override
    public PsychologistRevenueResponse getPsychologistRevenue(Long psychologistId) {

        // ownership : le psy ne peut voir que ses propres revenus
        if (SecurityUtils.hasRole("PSYCHOLOGIST")) {
            Long ownId = ownershipResolver.resolveOwnPsychologistId();
            if (!ownId.equals(psychologistId)) {
                throw new ForbiddenOperationException(
                        "Vous ne pouvez consulter que vos propres revenus"
                );
            }
        } else if (!SecurityUtils.hasRole("ADMIN")) {
            throw new ForbiddenOperationException("Accès réservé aux psychologues");
        }

        List<Payment> completedPayments = paymentRepository
                .findByPsychologistIdAndStatus(psychologistId, PaymentStatus.COMPLETED);

        BigDecimal totalGross = completedPayments.stream()
                .map(Payment::getAmount)
                .reduce(BigDecimal.ZERO, BigDecimal::add);

        YearMonth currentMonth = YearMonth.now();
        BigDecimal monthGross = completedPayments.stream()
                .filter(p -> p.getCreatedAt() != null
                        && YearMonth.from(p.getCreatedAt()).equals(currentMonth))
                .map(Payment::getAmount)
                .reduce(BigDecimal.ZERO, BigDecimal::add);

        BigDecimal commissionRatePercent = getOrCreateSettings().getCommissionRatePercent();

        PsychologistRevenueResponse response = new PsychologistRevenueResponse();
        response.setCommissionRatePercent(commissionRatePercent);
        response.setTotalGrossRevenue(totalGross);
        response.setTotalNetRevenue(applyCommission(totalGross, commissionRatePercent));
        response.setCurrentMonthGrossRevenue(monthGross);
        response.setCurrentMonthNetRevenue(applyCommission(monthGross, commissionRatePercent));

        return response;
    }

    // portefeuille du psy : solde dispo = revenu net total - total retiré
    @Override
    public PsychologistWalletResponse getPsychologistWallet(Long psychologistId) {

        PsychologistRevenueResponse revenue = getPsychologistRevenue(psychologistId);
        BigDecimal totalNetRevenue = revenue.getTotalNetRevenue();

        BigDecimal pendingGross = paymentRepository
                .findByPsychologistIdAndStatus(psychologistId, PaymentStatus.COMPLETED)
                .stream()
                .filter(p -> Boolean.TRUE.equals(p.getAwaitingSession()))
                .map(Payment::getAmount)
                .reduce(BigDecimal.ZERO, BigDecimal::add);
        BigDecimal pendingNet = applyCommission(pendingGross, revenue.getCommissionRatePercent());

        BigDecimal totalWithdrawn;
        List<WithdrawalResponse> history;
        try {
            totalWithdrawn = withdrawalRepository.sumWithdrawn(psychologistId);
            history = withdrawalRepository
                    .findByPsychologistIdOrderByCreatedAtDesc(psychologistId)
                    .stream()
                    .map(this::mapWithdrawal)
                    .collect(Collectors.toList());
        } catch (Exception ex) {
            LOGGER.error("[wallet] échec requête psychologist_withdrawals pour psy {} : {}",
                    psychologistId, ex.getMessage(), ex);
            throw ex;
        }
        BigDecimal availableBalance = totalNetRevenue.subtract(pendingNet).subtract(totalWithdrawn);
        if (availableBalance.signum() < 0) {
            availableBalance = BigDecimal.ZERO;
        }

        PsychologistWalletResponse wallet = new PsychologistWalletResponse();
        wallet.setAvailableBalance(availableBalance);
        wallet.setPendingBalance(pendingNet);
        wallet.setTotalNetRevenue(totalNetRevenue);
        wallet.setTotalWithdrawn(totalWithdrawn);
        wallet.setCommissionRatePercent(revenue.getCommissionRatePercent());
        wallet.setWithdrawals(history);

        return wallet;
    }

    // retrait simulé : vérifie le solde et enregistre le mouvement (statut COMPLETED d'emblée)
    @Override
    @Transactional
    public WithdrawalResponse withdraw(Long psychologistId, BigDecimal amount, String method) {

        withdrawalRepository.lockWalletOf(psychologistId);

        PsychologistWalletResponse wallet = getPsychologistWallet(psychologistId);

        if (amount.compareTo(BigDecimal.ZERO) <= 0) {
            throw new IllegalArgumentException("Le montant du retrait doit être supérieur à zéro");
        }

        if (wallet.getAvailableBalance().compareTo(amount) < 0) {
            throw new InsufficientBalanceException(
                    "Solde insuffisant : disponible "
                            + wallet.getAvailableBalance()
                            + " FCFA, demandé " + amount + " FCFA"
            );
        }

        PsychologistWithdrawal withdrawal = new PsychologistWithdrawal();
        withdrawal.setPsychologistId(psychologistId);
        withdrawal.setAmount(amount);
        withdrawal.setMethod(method);
        // statut positionné par @PrePersist si null -> COMPLETED

        return mapWithdrawal(withdrawalRepository.save(withdrawal));
    }

    @Override
    public List<PaymentResponse> getAllPaymentsForAdmin() {

        return paymentRepository.findAll()
                .stream()
                .map(this::mapToResponse)
                .collect(Collectors.toList());
    }

    @Override
    public BigDecimal refundCompletedPayments(Long appointmentId, Long patientId) {
        AppointmentSummary appointment = appointmentClient.getAppointmentById(appointmentId);
        boolean systemCancellation = SecurityUtils.hasRole("SERVICE");
        if (systemCancellation) {
            if (!appointment.getPatientId().equals(patientId)) {
                throw new ForbiddenOperationException(
                        "Le patient indiqué ne correspond pas à ce rendez-vous"
                );
            }
        } else if (!SecurityUtils.hasRole("PATIENT")
                || !appointment.getPatientId().equals(patientId)
                || !ownershipResolver.resolveOwnPatientId().equals(appointment.getPatientId())) {
            throw new ForbiddenOperationException(
                    "Vous ne pouvez demander le remboursement que de vos propres rendez-vous"
            );
        }
        boolean rejectedBySystem = systemCancellation && "REJECTED".equals(appointment.getStatus());
        if (!"CANCELLED".equals(appointment.getStatus()) && !rejectedBySystem) {
            throw new RuntimeException(
                    "Seul un rendez-vous annulé peut être remboursé"
            );
        }
        if (!systemCancellation && (appointment.getStartTime() == null
                || Duration.between(LocalDateTime.now(), appointment.getStartTime()).toHours() < 48)) {
            throw new RuntimeException(
                    "Remboursement impossible : l'annulation doit intervenir au moins 48 heures avant le rendez-vous"
            );
        }

        List<Payment> completed = paymentRepository.findByAppointmentId(appointmentId)
                .stream()
                .filter(p -> p.getStatus() == PaymentStatus.COMPLETED)
                .collect(Collectors.toList());

        BigDecimal totalRefunded = completed.stream()
                .map(Payment::getAmount)
                .reduce(BigDecimal.ZERO, BigDecimal::add);

        if (!completed.isEmpty()) {
            walletOutbox.refundAndScheduleCredits(completed).forEach(walletOutbox::tryProcess);
        }

        return totalRefunded;
    }

    @Override
    public void releaseForPsychologist(Long appointmentId) {

        if (!SecurityUtils.hasRole("SERVICE")) {
            throw new ForbiddenOperationException("Réservé aux services internes");
        }

        List<Payment> awaiting = paymentRepository.findByAppointmentId(appointmentId)
                .stream()
                .filter(p -> p.getStatus() == PaymentStatus.COMPLETED
                        && Boolean.TRUE.equals(p.getAwaitingSession()))
                .collect(Collectors.toList());

        awaiting.forEach(p -> p.setAwaitingSession(false));
        paymentRepository.saveAll(awaiting);
    }

    @Override
    public PaymentResponse refundByAdmin(Long paymentId, String reason) {

        if (reason == null || reason.trim().length() < 5) {
            throw new IllegalArgumentException("Indiquez le motif du remboursement");
        }

        Payment payment = paymentRepository.findById(paymentId)
                .orElseThrow(() -> new ResourceNotFoundException("Paiement introuvable"));

        if (payment.getStatus() != PaymentStatus.COMPLETED) {
            throw new IllegalArgumentException("Seul un paiement encaissé peut être remboursé");
        }

        payment.setRefundReason(reason.trim());
        payment.setRefundedByAdmin(true);

        walletOutbox.refundAndScheduleCredits(List.of(payment)).forEach(walletOutbox::tryProcess);

        String amount = payment.getAmount().stripTrailingZeros().toPlainString();

        if (payment.getPatientId() != null) {
            notificationClient.send(
                    payment.getPatientId(),
                    "Remboursement",
                    "L'administrateur vous a remboursé " + amount
                            + " FCFA sur votre solde PsyConnect. Motif : " + reason.trim(),
                    "PAYMENT",
                    "PATIENT"
            );
        }

        if (payment.getPsychologistId() != null) {
            notificationClient.send(
                    payment.getPsychologistId(),
                    "Paiement remboursé au patient",
                    "L'administrateur a remboursé au patient le paiement de " + amount
                            + " FCFA. Ce montant n'entre plus dans vos revenus. Motif : " + reason.trim(),
                    "PAYMENT",
                    "PSYCHOLOGIST"
            );
        }

        return mapToResponse(payment);
    }

    // Net = brut - commission, même calcul que dans AdminController
    private BigDecimal applyCommission(BigDecimal gross, BigDecimal commissionRatePercent) {
        BigDecimal commission = gross
                .multiply(commissionRatePercent)
                .divide(new BigDecimal("100"), 2, java.math.RoundingMode.HALF_UP);
        return gross.subtract(commission);
    }

    private PlatformSettings getOrCreateSettings() {
        return platformSettingsRepository.findById(SETTINGS_ID)
                .orElseGet(() -> {
                    PlatformSettings settings = new PlatformSettings();
                    settings.setId(SETTINGS_ID);
                    return platformSettingsRepository.save(settings);
                });
    }

    // notifie le patient et le psy
    private void sendPaymentNotification(AppointmentSummary appointment) {

        notificationClient.send(
                appointment.getPatientId(),
                "Paiement confirmé",
                "Votre paiement a été débité de votre solde PsyConnect et "
                        + "votre rendez-vous est confirmé.",
                "PAYMENT",
                "PATIENT"
        );

        notificationClient.send(
                appointment.getPsychologistId(),
                "Paiement reçu",
                "Le paiement d'un rendez-vous a été confirmé par le patient. "
                        + "Le rendez-vous est désormais payé.",
                "PAYMENT",
                "PSYCHOLOGIST"
        );
    }

    // paiements reçus par un psy, du plus récent au plus ancien (completed + refunded)
    @Override
    public List<PaymentTransactionDto> getTransactionsByPsychologistId(Long psychologistId) {

        // ownership : le psy ne peut voir que ses propres transactions
        if (SecurityUtils.hasRole("PSYCHOLOGIST")) {
            Long ownId = ownershipResolver.resolveOwnPsychologistId();
            if (!ownId.equals(psychologistId)) {
                throw new ForbiddenOperationException(
                        "Vous ne pouvez consulter que vos propres transactions"
                );
            }
        } else if (!SecurityUtils.hasRole("ADMIN")) {
            throw new ForbiddenOperationException("Accès réservé aux psychologues");
        }

        List<Payment> payments = paymentRepository.findByPsychologistId(psychologistId)
                .stream()
                .filter(p -> p.getStatus() == PaymentStatus.COMPLETED
                        || p.getStatus() == PaymentStatus.REFUNDED)
                .collect(Collectors.toList());

        BigDecimal commissionRatePercent = getOrCreateSettings().getCommissionRatePercent();

        return payments.stream()
                .sorted(Comparator.comparing(
                        Payment::getCreatedAt,
                        Comparator.nullsLast(Comparator.reverseOrder())
                ))
                .map(p -> {
                    BigDecimal gross = p.getAmount();
                    BigDecimal commission = gross
                            .multiply(commissionRatePercent)
                            .divide(new BigDecimal("100"), 2, java.math.RoundingMode.HALF_UP);

                    PaymentTransactionDto dto = new PaymentTransactionDto();
                    dto.setPaymentId(p.getId());
                    dto.setAppointmentId(p.getAppointmentId());
                    dto.setPatientId(p.getPatientId());
                    dto.setAppointmentStartTime(p.getAppointmentStartTime());
                    dto.setGrossAmount(gross);
                    dto.setNetAmount(gross.subtract(commission));
                    dto.setCommissionAmount(commission);
                    dto.setStatus(p.getStatus().name());
                    dto.setTransactionReference(p.getTransactionReference());
                    dto.setPaidAt(p.getCreatedAt());
                    return dto;
                })
                .collect(Collectors.toList());
    }

    private WithdrawalResponse mapWithdrawal(PsychologistWithdrawal w) {
        WithdrawalResponse r = new WithdrawalResponse();
        r.setId(w.getId());
        r.setPsychologistId(w.getPsychologistId());
        r.setAmount(w.getAmount());
        r.setMethod(w.getMethod());
        r.setStatus(w.getStatus());
        r.setCreatedAt(w.getCreatedAt());
        return r;
    }

    private PaymentResponse mapToResponse(Payment payment) {

        PaymentResponse response = new PaymentResponse();

        response.setId(payment.getId());
        response.setAppointmentId(payment.getAppointmentId());
        response.setAmount(payment.getAmount());
        response.setMethod(payment.getMethod());
        response.setStatus(payment.getStatus());
        response.setTransactionReference(payment.getTransactionReference());
        response.setCreatedAt(payment.getCreatedAt());
        response.setPatientId(payment.getPatientId());
        response.setPsychologistId(payment.getPsychologistId());
        response.setAppointmentStartTime(payment.getAppointmentStartTime());
        response.setRefundedAt(payment.getRefundedAt());
        response.setRefundReason(payment.getRefundReason());
        response.setRefundedByAdmin(Boolean.TRUE.equals(payment.getRefundedByAdmin()));

        return response;
    }
}
