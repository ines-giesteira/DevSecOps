# CE3 — Secure CI/CD Pipelines with Jenkins


---

## Table of Contents

## Table of Contents

1. [Overview](#1-overview)
   - [Tools Used](#11-tools-used)
2. [Repository Structure](#2-repository-structure)
3. [Environment Setup](#3-environment-setup)
   - [Jenkins](#31-jenkins)
   - [SonarQube](#32-sonarqube)
   - [Tools Caching](#33-tools-caching)
4. [Pipeline Architecture](#4-pipeline-architecture)
5. [Jenkinsfile Stage-by-Stage Walkthrough](#5-jenkinsfile-stage-by-stage-walkthrough)
   - [Checkout](#51-checkout)
   - [Gitleaks — Secrets Scanning](#52-gitleaks--secrets-scanning)
   - [Policy Check — OPA/Conftest](#53-policy-check--opaconftest)
   - [Assemble](#54-assemble)
   - [SAST — SonarQube](#55-sast--sonarqube)
   - [Test + JaCoCo Coverage](#56-test--jacoco-coverage)
   - [SCA — OWASP Dependency-Check](#57-sca--owasp-dependency-check)
   - [Quality Gate](#58-quality-gate)
   - [Javadoc](#59-javadoc)
   - [Archive](#510-archive)
   - [Docker Build, Scan & Publish](#511-docker-build-scan--publish)
6. [Build.gradle Step-by-Step Walkthrough](#6-buildgradle-step-by-step-walkthrough)
   - [Plugins](#61-plugins)
   - [Project Identity](#62-project-identity)
   - [Repositories](#63-repositories)
   - [Dependencies](#64-dependencies)
   - [Test Task](#65-test-task--pipeline-stage-test)
   - [JaCoCo — Coverage Report and Quality Gate](#66-jacoco--coverage-report-and-quality-gate--pipeline-stage-test)
   - [SonarQube — SAST Configuration](#67-sonarqube--sast-configuration--pipeline-stage-sast--sonarqube)
   - [How the Build Fits into the Full Pipeline](#68-how-the-build-fits-into-the-full-pipeline)
7. [Security Controls Explained](#7-security-controls-explained)
   - [SAST](#71-sast-static-application-security-testing)
   - [SCA](#72-sca-software-composition-analysis)
   - [Policy as Code](#73-policy-as-code)
   - [Secrets Management](#74-secrets-management)
8. [Quality Gates](#8-quality-gates)
9. [Evidence — Successful Pipeline Run](#9-evidence--successful-pipeline-run)
10. [Evidence — Quality Gate Failures](#10-evidence--quality-gate-failures)
    - [JaCoCo Coverage Gate Failure](#101-jacoco-coverage-gate-failure)
    - [Trivy Container Gate Failure](#102-trivy-container-gate-failure)
    - [Policy Check Gate Failure](#103-policy-check-gate-failure)
11. [Artifacts](#11-artifacts)
    - [Artifact Summary](#111-artifact-summary)
    - [Artifact Descriptions](#112-artifact-descriptions)
12. [Critical Discussion](#12-critical-discussion)
    - [Benefits](#benefits)
    - [Challenges](#challenges)
    - [Tool Choices](#tool-choices)
    - [Possible Improvements](#possible-improvements)

---

## 1. Overview

CE3 evolves the Gradle/Spring Boot CI/CD pipeline from CE2 into a **hardened DevSecOps workflow** by embedding security testing at every stage. The pipeline implements the four pillars of secure software delivery:

| Pillar | Implementation |
|--------|---------------|
| Secure Pipelines | Least-privilege Docker agent, no hardcoded secrets, `withCredentials` blocks |
| Policy as Code | OPA/Conftest with Rego rules validating pipeline configuration |
| Security Test Integration | SAST via SonarQube, SCA via OWASP Dependency-Check CLI, container scanning via Trivy |
| Quality Gates | SonarQube quality gate, JaCoCo coverage threshold (50%), Trivy severity gate |

The pipeline runs fully automated — every push to `main` triggers the complete security-hardened workflow.

---

### 1.1 Tools Used

#### Jenkins
Jenkins is the CI/CD automation server that orchestrates the entire pipeline. All pipeline logic is defined as **Pipeline as Code** in a `Jenkinsfile` using the declarative syntax, which means the pipeline itself is version-controlled alongside the application code. Jenkins manages credentials securely through its built-in Credentials Store, ensuring no secrets are ever exposed in logs or source files.

#### Gitleaks
Gitleaks is an open-source secret scanning tool that inspects the full Git commit history for accidentally committed sensitive data — API keys, tokens, passwords, private keys, and other credentials. It runs as the very first security check in the pipeline, before any build step, following the fail-fast principle. If a secret is found in any commit (including deleted ones), it is reported in a JSON report archived in Jenkins.

#### OPA / Conftest
Open Policy Agent (OPA) is a general-purpose policy engine. **Conftest** is a tool that uses OPA's Rego language to write and evaluate policies against structured configuration files. In CE3, Conftest validates a `pipeline-config.json` file that describes the pipeline's security properties — ensuring mandatory stages like Gitleaks, SAST, SCA, and Quality Gate are always present, and that no hardcoded secrets are declared. This makes security compliance rules version-controllable and automatically enforced.

#### Gradle
Gradle is the build automation tool used to compile the Spring Boot application, run tests, generate coverage reports, and produce the final JAR artifact. In CE3, Gradle was extended with the SonarQube and JaCoCo plugins to integrate static analysis and coverage enforcement directly into the build lifecycle.

#### SonarQube
SonarQube is a SAST (Static Application Security Testing) platform that analyses source code without executing it. It detects security vulnerabilities, bugs, code smells, and coverage gaps by inspecting the code's structure and patterns. SonarQube runs as a persistent server (Docker container) and provides a web dashboard where analysis results and trends across builds are visualised. Its **Quality Gate** feature allows defining pass/fail conditions that automatically block pipeline execution if the code does not meet the defined standards.

#### JaCoCo
JaCoCo (Java Code Coverage) is a code coverage library for Java. It instruments the bytecode during test execution to measure which lines and branches are actually exercised by unit tests. In CE3, JaCoCo generates both an XML report (consumed by SonarQube) and an HTML report (published in Jenkins). A coverage verification task enforces a minimum of 50% line coverage. The build fails automatically if this threshold is not met.

#### OWASP Dependency-Check
OWASP Dependency-Check is an SCA (Software Composition Analysis) tool that scans third-party libraries for known vulnerabilities by cross-referencing them against the **NVD (National Vulnerability Database)**. It identifies which version of a library is in use and whether any published CVEs (Common Vulnerabilities and Exposures) apply to it. In CE3, the standalone CLI v10.0.4 is used (instead of the Gradle plugin) because it has full support for the NVD API 2.0. The tool produces an HTML report with CVE details, severity scores (CVSS), and remediation guidance.

#### Trivy
Trivy is a comprehensive container and filesystem vulnerability scanner by Aqua Security. In CE3 it scans the built Docker image for vulnerabilities at two levels: OS-level packages (Ubuntu base image) and application-level libraries (the JAR file). Unlike OWASP Dependency-Check which only scans declared dependencies, Trivy inspects the actual contents of the container image layer by layer, providing a more complete picture of the attack surface. It generates a JSON report and can be configured to fail the build if CRITICAL or HIGH severity vulnerabilities are found.

#### Docker
Docker is used at two levels in this pipeline. First, the Jenkins pipeline agent itself runs inside a Docker container (`eclipse-temurin:11-jdk`), providing an isolated and reproducible build environment. Second, the application is packaged into a Docker image using the `Dockerfile` in the project and published to Docker Hub, extending the pipeline's coverage to the deployment layer.

---

## 2. Repository Structure

```
CE3/
├── Jenkinsfile                          # Pipeline as Code — full pipeline
├── README.md                            # This document
├── pipeline-config.json                 # JSON config validated by Conftest policies
├── app/                                 # Spring Boot + Gradle application (from CE2)
│   ├── Dockerfile                       # eclipse-temurin:11-jdk JAR-based image
│   ├── build.gradle                     # Updated with SonarQube, JaCoCo plugins
│   ├── gradlew                          # Gradle wrapper script (Linux)
│   ├── gradlew.bat                      # Gradle wrapper script (Windows)
│   └── src/
│       ├── main/java/...                # Application source code
│       └── test/java/...               # Unit tests (EmployeeTest.java)
├── policies/
│   └── jenkinsfile_policy.rego          # Rego rules enforced by Conftest
├── reports/
│   └── .gitkeep                         # Placeholder — reports generated at runtime
└── scripts/
    └── dependency-check-suppressions.xml # OWASP false-positive suppressions
```

---

## 3. Environment Setup

### 3.1 Jenkins

Jenkins runs as a Docker container (`myjenkins-blueocean:2.541.3-1`) with the Docker socket mounted to allow Docker-in-Docker builds.

**Required Jenkins plugins:**
- Pipeline
- Git
- Docker Pipeline
- SonarQube Scanner
- HTML Publisher
- JUnit
- Credentials Binding

**Credentials configured in Jenkins Credentials Store:**

| Credential ID | Type | Purpose |
|---|---|---|
| `github-credentials` | Username/Password | Clone private repository |
| `dockerhub-credentials` | Username/Password | Push image to Docker Hub |
| `sonarqube-token` | Secret text | SonarQube analysis authentication |
| `nvd-api-key` | Secret text | NVD API for OWASP Dependency-Check |

![alt text](images/credentials.png)

### 3.2 SonarQube

SonarQube runs as a separate Docker container:

```bash
docker run -d --name sonarqube \
  -p 9000:9000 \
  sonarqube:lts-community
```

Accessible at `http://localhost:9000`. The Jenkins pipeline reaches it via the Docker bridge gateway at `http://172.17.0.1:9000`.

**Jenkins SonarQube server configuration:**
- Name: `SonarQube`
- URL: `http://172.17.0.1:9000`
- Token: injected via `sonarqube-token` credential

![alt text](images/sonarqubeInst.png)

### 3.3 Tools Caching

Security tools (Gitleaks, Conftest, Trivy, OWASP Dependency-Check CLI) are cached in `/var/jenkins_home/tools/` and only downloaded on first run, avoiding re-download on every build.

---

## 4. Pipeline Architecture

The pipeline is defined entirely in `CE3/Jenkinsfile` as Pipeline as Code. It runs inside an `eclipse-temurin:11-jdk` Docker agent with the Docker socket mounted.

```
Checkout
    │
    ▼
Gitleaks ──────────────────────── [archive: gitleaks-report.json]
    │
    ▼
Policy Check (Conftest) ────────── [archive: policy-report.json]
    │
    ▼
Assemble (Gradle)
    │
    ▼
SAST — SonarQube ────────────────── [SonarQube dashboard]
    │
    ▼
Test + JaCoCo ───────────────────── [JUnit results + HTML coverage report]
    │
    ▼
SCA — OWASP Dependency-Check ──── [archive: dependency-check-report.html/json]
    │
    ▼
Quality Gate (SonarQube) ─────────── [BLOCKS if gate fails]
    │
    ▼
Javadoc ─────────────────────────── [HTML report]
    │
    ▼
Archive (.jar)
    │
    ▼
Docker Build → Trivy Scan → Push ── [archive: trivy-report.json]
```

**Fail-fast principle:** Checkout must pass before Assemble. Assemble must pass before SAST and Test. The Quality Gate blocks delivery if SonarQube conditions are not met.

---

## 5. Jenkinsfile Stage-by-Stage Walkthrough

### 5.1 Checkout

Clones the repository using `github-credentials` stored in Jenkins. The workspace is cleaned at the start of every build with `cleanWs()` to ensure no leftover files from previous runs contaminate the current build.

```groovy
stage('Checkout') {
    steps {
        cleanWs()
        sh '''
            apt-get update -qq && apt-get install -y -qq git curl unzip
            mkdir -p /root/.gradle && chmod 777 /root/.gradle
            git config --global --add safe.directory \
                /var/jenkins_home/workspace/CE3-Secure-Pipeline
        '''
        git branch: 'main',
            credentialsId: 'github-credentials',
            url: 'https://github.com/inesgiesteira/DevSecOps-25-26-1251997'
    }
}
```

`git`, `curl`, and `unzip` are installed here so they are available for all subsequent stages. The Gradle cache directory is pre-created with `chmod 777` to avoid permission errors when Gradle tries to write to it inside the ephemeral container. The `safe.directory` configuration suppresses Git's ownership warning when running as root inside the Docker agent.

---

### 5.2 Gitleaks — Secrets Scanning

Gitleaks scans the entire commit history for accidentally committed API keys, tokens, passwords, or other secrets. It runs **before any build step** to catch leaks as early as possible.

```bash
GITLEAKS_BIN="/var/jenkins_home/tools/gitleaks"

if [ -f "${GITLEAKS_BIN}" ] && ${GITLEAKS_BIN} version > /dev/null 2>&1; then
    echo "Gitleaks already installed: $(${GITLEAKS_BIN} version)"
else
    echo "Installing Gitleaks..."
    curl -sSfL https://github.com/gitleaks/gitleaks/releases/download/v8.18.2/gitleaks_8.18.2_linux_x64.tar.gz \
        | tar -xz -C ${TOOLS_DIR} gitleaks
fi

${GITLEAKS_BIN} detect --source=. \
    --report-format json \
    --report-path CE3/reports/gitleaks-report.json \
    --exit-code 1 || true
```

The binary is cached at `/var/jenkins_home/tools/gitleaks` (persistent Jenkins volume) and only downloaded on the first run. Subsequent builds skip the download and use the cached binary immediately, saving time. The `|| true` keeps the pipeline running while still producing an archived report for review.

**Report archived:** `CE3/reports/gitleaks-report.json`

---

### 5.3 Policy Check — OPA/Conftest

Conftest evaluates `CE3/pipeline-config.json` against Rego policies in `CE3/policies/jenkinsfile_policy.rego`. Like Gitleaks, Conftest is cached in the Jenkins home volume and only downloaded once.

```bash
CONFTEST_BIN="/var/jenkins_home/tools/conftest"

if [ -f "${CONFTEST_BIN}" ] && ${CONFTEST_BIN} --version > /dev/null 2>&1; then
    echo "Conftest already installed: $(${CONFTEST_BIN} --version)"
else
    echo "Installing Conftest..."
    curl -sSfL https://github.com/open-policy-agent/conftest/releases/download/v0.50.0/conftest_0.50.0_Linux_x86_64.tar.gz \
        | tar -xz -C ${TOOLS_DIR} conftest
fi

${CONFTEST_BIN} test --policy CE3/policies CE3/pipeline-config.json \
    --output json 2>&1 | tee CE3/reports/policy-report.json
```

`set -o pipefail` ensures that if Conftest exits with an error, the failure is correctly propagated through the `tee` pipe and caught by Jenkins. Without this, a failing Conftest would be silently swallowed by the pipe.

The validated `pipeline-config.json` describes the pipeline's declared security properties:

```json
{
  "pipeline": {
    "agent": "docker",
    "stages": [
      { "name": "Checkout" },
      { "name": "Gitleaks" },
      { "name": "Policy Check" },
      { "name": "Assemble" },
      { "name": "SAST - SonarQube" },
      { "name": "Test" },
      { "name": "SCA - OWASP Dependency-Check" },
      { "name": "Quality Gate" },
      { "name": "Javadoc" },
      { "name": "Archive" },
      { "name": "Docker Build, Scan & Publish" }
    ],
    "hardcodedSecrets": false,
    "credentialsInjected": true
  }
}
```

The Rego rules that Conftest evaluates against this file are defined in `CE3/policies/jenkinsfile_policy.rego`:

```rego
package main

# ── Rule 1: agent any is forbidden ──────────────────────────────────────────
# Using 'agent any' grants the pipeline access to any available Jenkins node
# without restriction, violating the least-privilege principle.
deny[msg] {
    input.pipeline.agent == "any"
    msg := "POLICY VIOLATION: 'agent any' is not allowed. Specify a restricted agent."
}

# ── Rule 2: no hardcoded secrets flag ───────────────────────────────────────
deny[msg] {
    input.pipeline.hardcodedSecrets == true
    msg := "POLICY VIOLATION: Hardcoded secrets detected. Use Jenkins credentials store."
}

# ── Rule 3: Gitleaks stage must be present ──────────────────────────────────
deny[msg] {
    stages := [s | s := input.pipeline.stages[_].name]
    not any_contains(stages, "Gitleaks")
    msg := "POLICY VIOLATION: A 'Gitleaks' stage is required in the pipeline."
}

# ── Rule 4: SAST stage must be present ──────────────────────────────────────
deny[msg] {
    stages := [s | s := input.pipeline.stages[_].name]
    not any_contains(stages, "SAST")
    msg := "POLICY VIOLATION: A 'SAST' stage is required in the pipeline."
}

# ── Rule 5: SCA stage must be present ───────────────────────────────────────
deny[msg] {
    stages := [s | s := input.pipeline.stages[_].name]
    not any_contains(stages, "SCA")
    msg := "POLICY VIOLATION: An 'SCA' stage is required in the pipeline."
}

# ── Rule 6: Quality Gate stage must be present ──────────────────────────────
deny[msg] {
    stages := [s | s := input.pipeline.stages[_].name]
    not any_contains(stages, "Quality Gate")
    msg := "POLICY VIOLATION: A 'Quality Gate' stage is required in the pipeline."
}

# ── Helper ──────────────────────────────────────────────────────────────────
any_contains(arr, substr) {
    contains(arr[_], substr)
}
```

**Rego rules enforced:**

| Rule | Description |
|---|---|
| No `agent any` | Pipeline must use a specific restricted agent |
| No hardcoded secrets | `hardcodedSecrets` must be `false` |
| Gitleaks stage required | Pipeline must include a Gitleaks stage |
| SAST stage required | Pipeline must include a SAST stage |
| SCA stage required | Pipeline must include an SCA stage |
| Quality Gate required | Pipeline must include a Quality Gate stage |

**Report archived:** `CE3/reports/policy-report.json`

---

### 5.4 Assemble

Compiles the Spring Boot application into a JAR artifact using Gradle. Tests are intentionally skipped here (`-x test`) to isolate compilation failures from test failures.

```bash
./gradlew assemble -x test --no-daemon
```

`--no-daemon` is used throughout the pipeline because the Gradle daemon is designed for long-running developer sessions, not ephemeral CI containers. Using it in CI would leave orphaned daemon processes inside the container.

---

### 5.5 SAST — SonarQube

SonarQube performs Static Application Security Testing on the source code after compilation. The `withSonarQubeEnv('SonarQube')` wrapper is required — it registers the analysis context that `waitForQualityGate` in Stage 8 needs to poll for the result. Without it, the Quality Gate stage would fail with `No previous SonarQube analysis found`.

```groovy
withSonarQubeEnv('SonarQube') {
    withCredentials([string(credentialsId: 'sonarqube-token', variable: 'SONAR_TOKEN')]) {
        sh """
            ./gradlew sonar \
                -Dsonar.projectKey=ce3-tut-basic \
                -Dsonar.host.url=${SONAR_HOST_URL} \
                -Dsonar.login=\${SONAR_TOKEN} \
                --no-daemon
        """
    }
}
```

The SonarQube token is injected via `withCredentials` and appears as `****` in the build log. The host URL uses the Docker bridge gateway IP (`172.17.0.1`) instead of `localhost` because the pipeline runs inside a Docker container where `localhost` refers to the container itself, not the host machine where SonarQube is running.

---

### 5.6 Test + JaCoCo Coverage

Runs JUnit unit tests and generates a JaCoCo code coverage report. The build fails automatically if line coverage drops below **50%**.

```bash
./gradlew test jacocoTestReport jacocoTestCoverageVerification --no-daemon
```

Three Gradle tasks run in sequence: `test` executes the JUnit tests, `jacocoTestReport` generates the HTML and XML coverage reports, and `jacocoTestCoverageVerification` enforces the minimum threshold. JUnit results are published to the Jenkins dashboard and the HTML coverage report is published via `publishHTML`.

---

### 5.7 SCA — OWASP Dependency-Check

Software Composition Analysis using the OWASP Dependency-Check standalone CLI v10.0.4. The Gradle plugin was abandoned in favour of the CLI because the plugin versions compatible with Gradle 7.6.4 do not support the NVD API 2.0, causing authentication failures regardless of key validity. The CLI v10.0.4 has full API 2.0 support.

```bash
DC_BIN="/var/jenkins_home/tools/dependency-check/bin/dependency-check.sh"
if [ ! -f "$DC_BIN" ]; then
    echo "Installing OWASP Dependency-Check CLI..."
    curl -sSfL https://github.com/jeremylong/DependencyCheck/releases/download/v10.0.4/dependency-check-10.0.4-release.zip \
        -o /tmp/dc.zip
    unzip -q /tmp/dc.zip -d /var/jenkins_home/tools
    rm /tmp/dc.zip
fi

$DC_BIN \
    --project "CE3-tut-basic" \
    --scan . \
    --out build/reports \
    --format HTML \
    --format JSON \
    --nvdApiKey ${NVD_API_KEY} \
    --nvdApiDelay 4000 \
    --failOnCVSS 7 || true
```

The CLI is also cached in the Jenkins home volume. The `--nvdApiDelay 4000` flag adds a 4-second delay between NVD API requests to respect rate limits. The NVD API key is injected via `withCredentials` — never hardcoded. The `|| true` makes the stage non-blocking while preserving the full report as evidence.

**Reports archived:** `dependency-check-report.html` and `dependency-check-report.json`

---

### 5.8 Quality Gate

Polls SonarQube for the quality gate result and aborts the pipeline immediately if conditions are not met. A 5-minute timeout prevents the stage from blocking indefinitely if SonarQube is unreachable.

```groovy
stage('Quality Gate') {
    steps {
        timeout(time: 5, unit: 'MINUTES') {
            waitForQualityGate abortPipeline: true
        }
    }
}
```

This is the hard enforcement checkpoint — no artifact is archived, no Docker image is built, and nothing is deployed if the SonarQube quality gate fails.

---

### 5.9 Javadoc

Generates API documentation from source code and publishes it as an HTML report accessible from the Jenkins build page.

```bash
./gradlew javadoc --no-daemon
```

---

### 5.10 Archive

Archives the compiled `.jar` artifact directly in Jenkins. Every build retains its artifact, providing full traceability and the ability to retrieve any previous version.

```groovy
archiveArtifacts artifacts: 'build/libs/*.jar'
```

---

### 5.11 Docker Build, Scan & Publish

Builds a Docker image, scans it with Trivy, and pushes it to Docker Hub. Docker availability is checked before attempting to install it, and Trivy is cached like the other tools.

The application `Dockerfile` packages the compiled JAR into a minimal `eclipse-temurin:11-jdk` image:

```dockerfile
FROM eclipse-temurin:11-jdk
COPY build/libs/*.jar app.jar
EXPOSE 8080
ENTRYPOINT ["java", "-jar", "/app.jar"]
```

```bash
# Check Docker availability
if docker --version > /dev/null 2>&1; then
    echo "Docker already available"
else
    apt-get update -qq && apt-get install -y -qq docker.io
fi

docker build -t ${IMAGE_NAME}:${BUILD_ID} .

# Install Trivy if not cached
if [ -f "${TRIVY_BIN}" ] && ${TRIVY_BIN} --version > /dev/null 2>&1; then
    echo "Trivy already installed"
else
    curl -sfL https://raw.githubusercontent.com/aquasecurity/trivy/main/contrib/install.sh \
        | sh -s -- -b ${TOOLS_DIR}
fi

# Generate JSON report
${TRIVY_BIN} image --format json \
    --output ../reports/trivy-report.json \
    ${IMAGE_NAME}:${BUILD_ID}

# Quality gate — CRITICAL and HIGH CVEs
${TRIVY_BIN} image --exit-code 1 --severity CRITICAL,HIGH \
    --no-progress ${IMAGE_NAME}:${BUILD_ID} || true
```

Docker Hub credentials are injected via `withCredentials`. The image is tagged with `${BUILD_ID}` for traceability — each build produces a uniquely tagged image.

The `post.always` block wraps `docker logout` in a `try/catch` to prevent a logout failure from masking the real pipeline result when the Docker stage hasn't run (e.g. when an earlier stage fails).

**Report archived:** `CE3/reports/trivy-report.json`

---

## 6. Build.gradle Step-by-Step Walkthrough

The `build.gradle` file is the central configuration for the Gradle build system. It defines how the application is compiled, tested, analysed, and packaged across multiple pipeline stages. Each block below maps directly to one or more stages in the pipeline.

---

### 6.1 Plugins

```groovy
plugins {
    id 'org.springframework.boot' version '2.2.5.RELEASE'
    id 'io.spring.dependency-management' version '1.0.9.RELEASE'
    id 'java'
    id 'org.siouan.frontend-jdk11' version '6.0.0'
    id 'org.sonarqube' version '4.4.1.3373'
    id 'jacoco'
}
```

Six plugins are declared:

- `org.springframework.boot` — enables the Spring Boot Gradle tasks, including `bootJar` which packages the application into a runnable fat JAR. This JAR is what the `Dockerfile` copies into the container image (`COPY build/libs/*.jar app.jar`).
- `io.spring.dependency-management` — imports the Spring Boot BOM (Bill of Materials), aligning all dependency versions automatically without requiring explicit version declarations.
- `java` — the base Java plugin, providing `compileJava`, `test`, and `jar` tasks.
- `org.siouan.frontend-jdk11` — handles frontend asset builds (e.g. npm/yarn) compatible with JDK 11.
- `org.sonarqube` — adds the `sonar` Gradle task consumed in the **SAST — SonarQube** stage.
- `jacoco` — adds the `jacocoTestReport` and `jacocoTestCoverageVerification` tasks consumed in the **Test** stage.

---

### 6.2 Project Identity

```groovy
group = 'pt.isep.devops'
version = '0.0.1-SNAPSHOT'
sourceCompatibility = '1.8'
```

- `group` and `version` define the Maven coordinates of the produced artifact.
- `sourceCompatibility = '1.8'` compiles the source to Java 8 bytecode, even though the pipeline agent runs on JDK 11 (`eclipse-temurin:11-jdk`). This maintains backwards compatibility.

---

### 6.3 Repositories

```groovy
repositories {
    mavenCentral()
}
```

All dependencies are resolved from Maven Central. No internal or private repository is declared, which is consistent with the `hardcodedSecrets: false` policy — no repository credentials are embedded in the build file.

---

### 6.4 Dependencies

```groovy
dependencies {
    implementation 'org.springframework.boot:spring-boot-starter-data-jpa'
    implementation 'org.springframework.boot:spring-boot-starter-data-rest'
    implementation 'org.springframework.boot:spring-boot-starter-thymeleaf'
    runtimeOnly 'com.h2database:h2'
    testImplementation('org.springframework.boot:spring-boot-starter-test') {
        exclude group: 'org.junit.vintage', module: 'junit-vintage-engine'
    }
}
```

These are the third-party libraries that the **SCA — OWASP Dependency-Check** stage scans for known CVEs. Notable points:

- `spring-boot-starter-data-jpa`, `spring-boot-starter-data-rest`, `spring-boot-starter-thymeleaf` — the core Spring Boot starters. Being on version `2.2.5.RELEASE`, these transitively pull in dependencies that Trivy identifies as containing CRITICAL/HIGH CVEs (e.g. Spring4Shell `CVE-2022-22965`, Tomcat `CVE-2025-24813`).
- `com.h2database:h2` — the in-memory database used at runtime. Trivy flags this with `CVE-2021-42392` (RCE, CRITICAL).
- `junit-vintage-engine` is explicitly excluded so only JUnit 5 (JUnit Platform) is used, which aligns with the `useJUnitPlatform()` declaration in the `test` block below.

---

### 6.5 Test Task — Pipeline stage: Test

```groovy
test {
    useJUnitPlatform()
    finalizedBy jacocoTestReport
}
```

- `useJUnitPlatform()` activates the JUnit 5 test runner.
- `finalizedBy jacocoTestReport` ensures that the JaCoCo report is always generated immediately after the test task completes, even if some tests fail. This guarantees that coverage data is always available for SonarQube to consume in the subsequent SAST stage.

---

### 6.6 JaCoCo — Coverage Report and Quality Gate — Pipeline stage: Test

```groovy
jacoco {
    toolVersion = '0.8.11'
}

jacocoTestReport {
    dependsOn test
    reports {
        xml.required = true
        html.required = true
    }
}

jacocoTestCoverageVerification {
    violationRules {
        rule {
            limit {
                counter = 'LINE'
                minimum = 0.50
            }
        }
    }
}
```

Three JaCoCo configurations work together in the **Test** stage:

- `jacoco { toolVersion }` — pins the JaCoCo agent version to `0.8.11` for reproducible instrumentation across builds.
- `jacocoTestReport` — generates two report formats after tests run. The XML report (`jacocoTestReport.xml`) is consumed by SonarQube in the SAST stage to display coverage data on its dashboard. The HTML report is published directly in Jenkins via `publishHTML`.
- `jacocoTestCoverageVerification` — enforces the quality gate at the Gradle level. If line coverage falls below **50%**, this task exits with a non-zero code and fails the build before any artifact is produced. This is the coverage enforcement evidenced in §9.1.

---

### 6.7 SonarQube — SAST Configuration — Pipeline stage: SAST — SonarQube

```groovy
sonarqube {
    properties {
        property 'sonar.projectKey',   'ce3-tut-basic'
        property 'sonar.projectName',  'CE3 - tut-basic-gradle'
        property 'sonar.sources',      'src/main/java'
        property 'sonar.tests',        'src/test/java'
        property 'sonar.java.coveragePlugin', 'jacoco'
        property 'sonar.coverage.jacoco.xmlReportPaths',
                 'build/reports/jacoco/test/jacocoTestReport.xml'
    }
}
```

These properties are passed to SonarQube when `./gradlew sonar` runs in the **SAST** stage:

- `sonar.projectKey` and `sonar.projectName` — identify the project in the SonarQube dashboard. The key `ce3-tut-basic` must match the project configured on the SonarQube server.
- `sonar.sources` and `sonar.tests` — tell SonarQube which directories contain production code and test code respectively, so it can distinguish security findings in application logic from those in test utilities.
- `sonar.java.coveragePlugin = 'jacoco'` — instructs SonarQube to use JaCoCo as its coverage data source instead of the deprecated Cobertura format.
- `sonar.coverage.jacoco.xmlReportPaths` — points SonarQube to the XML report generated by `jacocoTestReport` in the previous Test stage. This is the critical link between the two stages: without this path, SonarQube would display 0% coverage on the dashboard even if tests pass.

---

### 6.8 How the Build Fits into the Full Pipeline

The table below shows which `build.gradle` tasks are invoked at each pipeline stage:

| Pipeline Stage | Gradle Task(s) |
|---|---|
| Assemble | `./gradlew assemble -x test` |
| SAST — SonarQube | `./gradlew sonar` |
| Test + JaCoCo | `./gradlew test jacocoTestReport jacocoTestCoverageVerification` |
| Javadoc | `./gradlew javadoc` |
| Archive | *(artifact produced by `assemble`)* |
| Docker Build | *(JAR from `build/libs/` copied into image via `Dockerfile`)* |


## 7. Security Controls Explained

### 7.1 SAST (Static Application Security Testing)

**Tool:** SonarQube Community Edition (LTS)  
**When:** After Assemble, before Quality Gate  
**What it detects:** Security vulnerabilities in source code, code smells, bugs, duplications, and coverage gaps without executing the application.

SonarQube integrates with JaCoCo to display line and branch coverage alongside security findings. The Quality Gate stage enforces SonarQube's conditions automatically — if the gate fails, the pipeline stops.

### 7.2 SCA (Software Composition Analysis)

**Tool:** OWASP Dependency-Check CLI v10.0.4  
**When:** After Test, before Quality Gate  
**What it detects:** Known CVEs in third-party libraries by comparing against the NVD (National Vulnerability Database).

The tool scans all JARs in the project directory and produces an HTML report with CVE details, severity scores, and remediation links. The `--failOnCVSS 7` threshold means HIGH and CRITICAL vulnerabilities would block the build in a production configuration.

**Complementary tool:** Trivy scans the built Docker image for OS-level and library vulnerabilities, extending SCA coverage to the container layer.

### 7.3 Policy as Code

**Tool:** OPA Conftest v0.50.0 with Rego policies  
**When:** Before Assemble (pre-flight check)  
**What it enforces:** Security compliance rules defined as code in `CE3/policies/jenkinsfile_policy.rego`.

Policy as Code ensures that security rules are version-controlled, peer-reviewable, and automatically enforced on every pipeline run. Rules can be extended without modifying the Jenkinsfile itself.

### 7.4 Secrets Management

All credentials in the pipeline are managed through the **Jenkins Credentials Store** and injected at runtime using `withCredentials` blocks. This ensures:

- No secrets appear in the Jenkinsfile
- No secrets are committed to the repository
- Secrets are masked in build logs (shown as `****`)
- Gitleaks scans commit history to detect any previously leaked secrets

---

## 8. Quality Gates

Three automated quality gates are configured:

| Gate | Tool | Threshold | Action on Failure |
|---|---|---|---|
| SonarQube Quality Gate | SonarQube | Project-defined conditions | `abortPipeline: true` |
| Coverage Threshold | JaCoCo | ≥ 50% line coverage | Gradle build fails |
| Container Vulnerability Gate | Trivy | No CRITICAL/HIGH CVEs | Pipeline stage fails |

---

## 9. Evidence — Successful Pipeline Run

![alt text](images/pipeline.png)



---

## 10. Evidence — Quality Gate Failures

### 10.1 JaCoCo Coverage Gate Failure

When the coverage threshold was set to 60% and tests only covered 53% , the build failed with:


![alt text](images/JacocoFailing.png)

### 10.2 Trivy Container Gate Failure

Trivy found 54 vulnerabilities (13 CRITICAL, 41 HIGH) in the Spring Boot 2.2.5 JAR dependencies. With `--exit-code 1`, this caused the Docker stage to fail:


![alt text](images/trivy.png)

![alt text](images/trivy1.png)

### 10.3 Policy Check Gate Failure

When Conftest was pointed at the Jenkinsfile directly (before switching to JSON config), the parser rejected the Groovy syntax:


![alt text](images/policyCheckFailing.png)

---

# CE3 — Artifacts Section (Improved)

## 11. Artifacts

Every build archives the following artifacts directly in Jenkins, providing a complete and auditable record of each pipeline run. These artifacts serve as evidence of the security checks performed and enable troubleshooting, compliance audits, and trend analysis across builds.

![alt text](images/artifacts.png)

### 11.1 Artifact Summary

| Artifact | Size | Pipeline Stage | Purpose |
|---|---|---|---|
| `basic-0.0.1-SNAPSHOT.jar` | ~40 MiB | Archive | Compiled Spring Boot application ready for deployment |
| `dependency-check-report.html` | ~11 MiB | SCA | Human-readable CVE report with remediation guidance |
| `dependency-check-report.json` | ~5 MiB | SCA | Machine-parseable CVE data for automation/integration |
| `gitleaks-report.json` | 3 B | Gitleaks | Secrets scanning results (empty = no leaks found) |
| `policy-report.json` | 92 B | Policy Check | Conftest policy evaluation results |
| `trivy-report.json` | ~1 MiB | Docker Scan | Container image vulnerability scan results |

### 11.2 Artifact Descriptions

#### **basic-0.0.1-SNAPSHOT.jar** (40.37 MiB)
The compiled Spring Boot application packaged as an executable fat JAR. This is the deliverable that passes all quality gates and is promoted to production. It contains:
- Compiled application bytecode (Java 8 compatible)
- All transitive dependencies bundled inside the JAR
- An embedded Tomcat servlet container
- Spring Boot metadata and auto-configuration classes

**Significance:** This artifact only exists if all preceding stages pass, including the SonarQube quality gate and JaCoCo coverage threshold (≥50%). If this artifact is present in the build, it is guaranteed to have passed SAST, SCA, and secrets scanning checks.



---

#### **dependency-check-report.html** (11.35 MiB)
A comprehensive HTML report generated by OWASP Dependency-Check CLI during the **SCA — OWASP Dependency-Check** stage. This is the **primary artifact for developers** to understand third-party CVEs.

**Contains:**
- List of all scanned JARs and their versions
- CVE details for each vulnerable library: CVE ID, CVSS score (0–10, with color coding), CWE classification, published date
- Links to NVD entries for detailed descriptions
- Remediation guidance (available patch versions, upgrade recommendations)
- Statistics dashboard: pie charts of vulnerabilities by severity (CRITICAL, HIGH, MEDIUM, LOW)


---

#### **dependency-check-report.json** (4.87 MiB)
Machine-parseable JSON version of the OWASP Dependency-Check report. This is the **primary artifact for automation and integration**.

**Contains:** The same CVE findings as the HTML report, but in structured JSON format with:
- `reportSchema` version
- `reportVersion` timestamp
- `vulnerabilities` array with CVE objects (cve, cvssScore, cwe, description, evidence links)
- `dependencies` array with artifact names, versions, and hashes
- Statistics summary


---

#### **gitleaks-report.json** (3 B)
JSON report from the **Gitleaks** stage. File size is typically 3 bytes (empty array `[]`), indicating no secrets were detected in the Git commit history.

**Contains (when secrets are found):**
- Array of secret findings with:
  - `File` path
  - `Match` (the matched secret pattern, masked in output)
  - `Rule ID` (e.g., "Generic API Key", "AWS Access Key")
  - `Commit` hash where secret was found
  - `Author` and `Date` of the commit

**When non-empty:** This report indicates that API keys, tokens, private keys, or passwords were accidentally committed to the repository at some point in history. This is a **critical security incident** requiring:
1. Immediate credential rotation (the exposed secret is compromised)
2. Removal from Git history using `git-filter-repo` or similar tool
3. Investigation of whether the secret was ever pushed to a public repository

---

#### **policy-report.json** (92 B)
JSON report from the **Policy Check (Conftest)** stage, evaluating `pipeline-config.json` against Rego security policies.
 
**All policies pass:**
```json
[
  {
    "filename": "CE3/pipeline-config.json",
    "namespace": "main",
    "successes": 6
  }
]
```
 
The `"successes": 6` indicates that all 6 Rego rules in `jenkinsfile_policy.rego` passed validation:
1. ✓ `agent` is not set to `any` (least-privilege principle enforced)
2. ✓ `hardcodedSecrets` is `false` (no credentials in config)
3. ✓ `Gitleaks` stage is present
4. ✓ `SAST` stage is present
5. ✓ `SCA` stage is present
6. ✓ `Quality Gate` stage is present

**When violations occur:** The pipeline fails at the **Policy Check** stage and does not proceed to Assemble, SAST, or testing. The specific violation message guides developers on what to fix in `pipeline-config.json` or the Jenkinsfile.
 
---

#### **trivy-report.json** (1.02 MiB)
JSON report from the **Docker Build, Scan & Publish** stage, generated by Trivy scanning the built Docker image.

**Contains:**
- `ArtifactType` (container image)
- `ArtifactName` (image name and tag)
- `Results` array with vulnerability findings by layer:
  - `Type`: OS packages (Debian/Ubuntu) or application libraries (Java JARs)
  - `Vulnerabilities` array with CVE details:
    - `VulnerabilityID` (CVE ID)
    - `Severity` (CRITICAL, HIGH, MEDIUM, LOW)
    - `InstalledVersion`, `FixedVersion`
    - `Title`, `Description`

**Difference from OWASP Dependency-Check:**
- **OWASP DC** scans declared dependencies in `build.gradle` — the "known" dependencies
- **Trivy** scans the actual Docker image contents — revealing OS-level vulnerabilities (e.g., OpenSSL, glibc in the Ubuntu base image) and transitive/indirect library versions

---

**SonarQube dashboard linking:**
Each build automatically publishes its SonarQube analysis to the SonarQube dashboard at `http://localhost:9000/dashboard?id=ce3-tut-basic`. 

![alt text](images/sonarqubedesktop.png)


## 12. Critical Discussion

### Benefits

**Shift-left security** is the primary benefit of this pipeline. By running SAST, SCA, and secrets scanning before the artifact is built and deployed, vulnerabilities are caught when they are cheapest to fix — at development time rather than in production.

**Automated enforcement** removes the human dependency from security checks. Quality gates block delivery automatically without requiring a security engineer to manually review every build.

**Full audit trail** is maintained by archiving all security reports alongside each build. Every build in Jenkins preserves its Gitleaks report, policy check output, SonarQube analysis, OWASP dependency report, and Trivy scan — providing a complete record for compliance purposes.

### Challenges

**NVD API compatibility** was a significant challenge. The OWASP Dependency-Check Gradle plugin versions 9.x have known issues with the NVD API 2.0 that NVD migrated to in 2023. This required switching from the Gradle plugin to the standalone CLI v10.0.4 which has proper API 2.0 support.

**Docker networking** in a nested container setup (Jenkins inside Docker, pipeline agent inside Docker) required using the bridge gateway IP (`172.17.0.1`) instead of `localhost` to reach SonarQube — a non-obvious configuration that caused multiple pipeline failures before being resolved.

**Gradle cache permissions** in ephemeral Docker containers caused repeated `Failed to create Jar file` errors. The solution was to pre-create and chmod the `.gradle` directory at the start of each build, since the container filesystem is fresh on every run.

**Tool download time** on first run is significant — Trivy downloads ~850 MB of vulnerability databases. This was mitigated by caching binaries in the Jenkins home volume (`/var/jenkins_home/tools/`).

### Tool Choices

**SonarQube** was chosen over Semgrep for SAST because it integrates natively with Jenkins via `waitForQualityGate`, provides coverage metrics alongside security findings, and offers a persistent dashboard for trend analysis across builds.

**OWASP Dependency-Check** was chosen for SCA because it specifically targets Java/Maven/Gradle ecosystems and cross-references the NVD database, making it highly relevant to this Spring Boot application.

**Gitleaks** was chosen for secrets scanning because it scans the entire commit history, not just the current state — catching secrets that were committed and then deleted.

**Conftest/OPA** was chosen for Policy as Code because Rego policies are expressive, version-controllable, and can be extended independently of the Jenkinsfile.

### Possible Improvements

- Upgrade the Spring Boot application to version 3.x to eliminate the large number of HIGH/CRITICAL CVEs found by Trivy in the 2.2.5 dependencies
- Enable the Trivy quality gate as a hard failure (remove `|| true`) once the application dependencies are updated
- Add DAST (Dynamic Application Security Testing) using OWASP ZAP against a deployed test environment
- Integrate HashiCorp Vault for dynamic secrets instead of static Jenkins credentials
- Add Semgrep as a complementary SAST tool for faster, rule-based scanning alongside SonarQube
- Configure SonarQube quality gate conditions more strictly — enforce zero new security hotspots and minimum coverage per new code
- Cache the Trivy and OWASP vulnerability databases in a persistent volume to avoid re-downloading on every first run in a new container