# Discovery service (Eureka).
# Build the jar first with the Maven wrapper, then build the image from this folder:
#   cd services/discovery && ./mvnw -B verify && docker build -t codevault/discovery .
# The image only packages the jar that was just built and tested: no JDK, no Maven, no build tools inside.
# The base image is pinned to an exact tag (never :latest).
FROM eclipse-temurin:21.0.13_9-jre-noble

# Non-root user: if the app is ever compromised, it has no root rights in the container.
RUN groupadd --system --gid 10001 app \
 && useradd --system --uid 10001 --gid app --no-create-home --shell /usr/sbin/nologin app
WORKDIR /app
COPY --chown=app:app target/discovery-*.jar app.jar

# application.yml binds to 127.0.0.1 by default (safe for "java -jar"). In a container the app must
# listen on all interfaces, or the published port could not reach it. The host side of the port is
# bound to 127.0.0.1 by Docker or Compose.
ENV SERVER_ADDRESS=0.0.0.0
EXPOSE 8761
USER app

# Heap capped at 192 MB (the spec budgets about 0.25 GB for this service). If the JVM runs out of memory,
# it exits, so Docker can restart it, instead of staying half alive.
ENTRYPOINT ["java", "-Xmx192m", "-XX:+ExitOnOutOfMemoryError", "-jar", "/app/app.jar"]
