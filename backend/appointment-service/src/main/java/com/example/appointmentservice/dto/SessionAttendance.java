package com.example.appointmentservice.dto;

import java.time.LocalDateTime;

import lombok.Getter;
import lombok.Setter;

@Getter
@Setter
public class SessionAttendance {

    private Long appointmentId;
    private LocalDateTime patientJoinedAt;
    private LocalDateTime psychologistJoinedAt;
}
