
package com.portfolio.backend;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.boot.CommandLineRunner;
import org.springframework.context.annotation.Bean;
import com.portfolio.backend.repository.UserRepository;
import com.portfolio.backend.model.User;
import org.springframework.security.crypto.password.PasswordEncoder;

@SpringBootApplication
public class BackendApplication {
    public static void main(String[] args) {
        SpringApplication.run(BackendApplication.class, args);
    }

    @Bean
    public CommandLineRunner initData(UserRepository userRepository, PasswordEncoder passwordEncoder,
                                      @Value("${admin.initial-password:}") String initialPassword) {
        return args -> {
            // Only create the admin once. An existing admin password is never changed at startup.
            if (userRepository.findByUsername("admin").isPresent()) {
                return;
            }
            if (initialPassword.isBlank()) {
                System.err.println("No admin user exists. Set ADMIN_INITIAL_PASSWORD to create one.");
                return;
            }
            User admin = new User();
            admin.setUsername("admin");
            admin.setPassword(passwordEncoder.encode(initialPassword));
            admin.setRole("ADMIN");
            userRepository.save(admin);
            System.out.println("Initial admin user created.");
        };
    }
}
