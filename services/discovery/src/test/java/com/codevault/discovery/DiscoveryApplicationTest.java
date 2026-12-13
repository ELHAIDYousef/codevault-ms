package com.codevault.discovery;

import static org.assertj.core.api.Assertions.assertThat;

import java.util.Properties;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.config.YamlPropertiesFactoryBean;
import org.springframework.cloud.netflix.eureka.server.EnableEurekaServer;
import org.springframework.core.annotation.AnnotatedElementUtils;
import org.springframework.core.io.ClassPathResource;

/**
 *
 * @author Yousef ELHAID
 */
class DiscoveryApplicationTest {

  private static Properties config;

  @BeforeAll
  static void loadConfig() {
    YamlPropertiesFactoryBean yaml = new YamlPropertiesFactoryBean();
    yaml.setResources(new ClassPathResource("application.yml"));
    config = yaml.getObject();
  }

  @Test
  void applicationIsAnEurekaServer() {
    assertThat(AnnotatedElementUtils.hasAnnotation(DiscoveryApplication.class, EnableEurekaServer.class))
        .isTrue();
  }

  @Test
  void listensOnTheEurekaPort() {
    assertThat(config.getProperty("server.port")).isEqualTo("8761");
  }

  @Test
  void listensOnLoopbackByDefault() {
    // Safe by default: a plain "java -jar" is not reachable from the network.
    // The Dockerfile overrides this with SERVER_ADDRESS=0.0.0.0, because a container needs it.
    assertThat(config.getProperty("server.address")).isEqualTo("127.0.0.1");
  }

  @Test
  void doesNotRegisterWithItselfOrFetchTheRegistry() {
    assertThat(config.getProperty("eureka.client.register-with-eureka")).isEqualTo("false");
    assertThat(config.getProperty("eureka.client.fetch-registry")).isEqualTo("false");
  }

  @Test
  void exposesOnlyHealthAndInfoOverHttp() {
    assertThat(config.getProperty("management.endpoints.web.exposure.include")).isEqualTo("health,info");
  }
}
