package com.codevault.discovery;

import static org.assertj.core.api.Assertions.assertThat;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.http.HttpStatusCode;
import org.springframework.http.MediaType;
import org.springframework.web.client.RestClient;

/**
 *
 * @author Yousef ELHAID
 */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
class DiscoveryApplicationIT {

  @LocalServerPort
  private int port;

  private RestClient client;

  @BeforeEach
  void setUp() {
    client = RestClient.builder().baseUrl("http://127.0.0.1:" + port).build();
  }

  private HttpStatusCode statusOf(String path) {
    return client.get().uri(path).exchange((request, response) -> response.getStatusCode());
  }

  @Test
  void healthEndpointReportsUp() {
    String body = client.get().uri("/actuator/health").retrieve().body(String.class);
    assertThat(body).contains("\"status\":\"UP\"");
  }

  @Test
  void eurekaDashboardAnswers() {
    assertThat(statusOf("/").value()).isEqualTo(200);
  }

  @Test
  void eurekaRegistryAnswersWithJson() {
    String body =
        client.get().uri("/eureka/apps").accept(MediaType.APPLICATION_JSON).retrieve().body(String.class);
    assertThat(body).contains("applications");
  }

  @Test
  void sensitiveActuatorEndpointsAreNotExposed() {
    assertThat(statusOf("/actuator/env").value()).isEqualTo(404);
    assertThat(statusOf("/actuator/beans").value()).isEqualTo(404);
  }
}
