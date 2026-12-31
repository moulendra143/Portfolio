# Build stage
FROM maven:3.9-eclipse-temurin-17 AS build
WORKDIR /app
COPY pom.xml .
RUN mvn -B -q dependency:go-offline
COPY src ./src
RUN mvn -B -q clean package -DskipTests

# Run stage
FROM eclipse-temurin:17-jre
WORKDIR /app
RUN useradd --system --no-create-home appuser
COPY --from=build /app/target/*.jar app.jar
# Resume and certificate PDFs served by /api/files and /api/resumes/download
COPY uploads ./uploads
USER appuser
EXPOSE 8080
ENTRYPOINT ["java", "-jar", "app.jar"]
