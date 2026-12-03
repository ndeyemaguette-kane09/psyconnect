FROM eclipse-temurin:17-jre
RUN groupadd --system psyconnect && useradd --system --gid psyconnect --no-create-home psyconnect
WORKDIR /app
COPY build/libs/*.jar app.jar
RUN mkdir -p /app/uploads && chown psyconnect:psyconnect /app/uploads
USER psyconnect
EXPOSE 8082
ENTRYPOINT ["java", "-jar", "app.jar"]
