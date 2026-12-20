package com.example.sessionservice.dto;

import java.time.LocalDateTime;

import lombok.Getter;
import lombok.Setter;

@Getter
@Setter
public class AttendanceResponse {

    private Long appointmentId;
    private LocalDateTime patientJoinedAt;
    private LocalDateTime psychologistJoinedAt;
}
