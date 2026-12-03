FROM eclipse-temurin:17-jre
RUN groupadd --system psyconnect && useradd --system --gid psyconnect --no-create-home psyconnect
WORKDIR /app
COPY build/libs/*.jar app.jar
USER psyconnect
EXPOSE 8080
ENTRYPOINT ["java", "-jar", "app.jar"]
