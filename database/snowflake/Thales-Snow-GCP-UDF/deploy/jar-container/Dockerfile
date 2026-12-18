FROM maven:3.9-eclipse-temurin-17 AS framework
RUN mvn -B org.apache.maven.plugins:maven-dependency-plugin:3.8.1:copy \
    -Dartifact=com.google.cloud.functions.invoker:java-function-invoker:1.3.1 \
    -DoutputDirectory=/framework

FROM eclipse-temurin:17-jre
WORKDIR /app
COPY --from=framework /framework/java-function-invoker-1.3.1.jar /app/invoker.jar
COPY function.jar /app/function.jar
ENV PORT=8080
EXPOSE 8080
CMD ["sh", "-c", "exec java -jar /app/invoker.jar --classpath /app/function.jar --target com.example.ThalesGCPSnowCRDPBulkFPE --port \"${PORT}\""]
