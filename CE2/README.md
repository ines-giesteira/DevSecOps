# CE2 — CI/CD Pipelines with Jenkins

---

# Table of Contents

1. [Jenkins and CI/CD](#1-jenkins-and-cicd)
   - 1.1 [What is Jenkins?](#11-what-is-jenkins)
   - 1.2 [CI/CD with Jenkins](#12-cicd-with-jenkins)
2. [Setup](#2-setup)
   - 2.1 [Jenkins](#21-jenkins)
   - 2.2 [Unit Tests](#22-unit-tests)
3. [Pipeline — Spring Boot Application](#3-pipeline--spring-boot-application)
   - 3.1 [Dockerfile](#31-dockerfile)
   - 3.2 [Jenkinsfile](#32-jenkinsfile)
   - 3.3 [Credentials](#33-credentials)
4. [Build Pipeline](#4-build-pipeline)
   - 4.1 [Jenkins Job Configuration](#41-jenkins-job-configuration)
   - 4.2 [Pipeline — Spring Boot Application](#42-pipeline--spring-boot-application)
   - 4.3 [Pipeline - Build Now](#43-pipeline---build-now)

---

# 1. Jenkins and CI/CD

## 1.1. What is Jenkins?

Jenkins is an open-source automation server written in Java, widely used to implement CI/CD (Continuous Integration and Continuous Delivery/Deployment) pipelines. It was originally forked from the Hudson project and is currently one of the most popular DevOps tools available.

Jenkins supports a wide range of plugins (over 1800) that allow integration with virtually any tool in the development lifecycle, from version control systems like Git, to build tools like Gradle and Maven, to containerization platforms like Docker.

## 1.2. CI/CD with Jenkins

**Continuous Integration (CI)** is the practice of automatically building and testing code every time a change is pushed to the repository. This allows teams to detect integration issues early and maintain a consistently working codebase.

**Continuous Delivery (CD)** extends CI by automatically deploying the application to a staging or production environment after a successful build and test cycle.

Jenkins implements CI/CD through **Pipelines**, which are defined as code in a file called `Jenkinsfile`. This file is stored in the repository alongside the application code, following the **Pipeline as Code** principle. This means the build process is versioned, auditable, and reproducible.

### Pipeline Syntax

Jenkins supports two pipeline syntaxes:

- **Declarative Pipeline** — more structured and easier to read, recommended for most use cases
- **Scripted Pipeline** — more flexible, based on Groovy, suitable for complex logic

In this exercise, the **Declarative Pipeline** syntax was used.

### Key Concepts

| Concept | Description |
|---|---|
| **Job** | The basic unit of work in Jenkins — a pipeline or a build task |
| **Stage** | A logical grouping of steps within a pipeline (e.g., Build, Test, Deploy) |
| **Step** | A single task within a stage (e.g., run a shell command, archive a file) |
| **Node/Agent** | The machine or container where the pipeline runs |
| **Workspace** | The directory where Jenkins checks out the source code and runs the build |
| **Artifact** | A file produced by the build (e.g., a JAR, WAR, or ZIP file) |

---

---

# 2. Setup

## 2.1 Jenkins

Jenkins was installed using Docker, following the [official Jenkins documentation](https://www.jenkins.io/doc/book/installing/docker/). The setup uses **two containers** communicating on a shared Docker network:

- **`jenkins-docker`** — a Docker-in-Docker (dind) container that provides Docker capabilities
- **`jenkins-blueocean`** — the Jenkins container that runs the pipelines

This architecture is necessary because Jenkins itself runs inside a container, and without a separate Docker daemon, it cannot execute Docker commands (such as building and pushing images). The `jenkins-docker` container exposes a Docker API that the Jenkins container connects to via TLS.
```
┌─────────────────────────────────────────┐
│            Docker Network: jenkins       │
│                                         │
│  ┌──────────────────┐  ┌─────────────┐  │
│  │ jenkins-blueocean│  │jenkins-docker│  │
│  │  (Jenkins CI)    │◄─►│  (dind)     │  │
│  │  port 8080       │  │  port 2376  │  │
│  └──────────────────┘  └─────────────┘  │
└─────────────────────────────────────────┘
```

### Step 1 — Create a Docker network

A dedicated network is created so both containers can communicate with each other:
```bash
docker network create jenkins
```

### Step 2 — Run the Docker-in-Docker (dind) container

This container provides a Docker daemon accessible by Jenkins via TLS on port 2376:
```bash
docker run --name jenkins-docker --rm --detach \
  --privileged --network jenkins --network-alias docker \
  --env DOCKER_TLS_CERTDIR=/certs \
  --volume jenkins-docker-certs:/certs/client \
  --volume jenkins-data:/var/jenkins_home \
  --publish 2376:2376 \
  docker:dind --storage-driver overlay2
```

| Flag | Description |
|---|---|
| `--privileged` | Required for Docker-in-Docker to work |
| `--network-alias docker` | Makes this container reachable as `docker` on the network |
| `--env DOCKER_TLS_CERTDIR=/certs` | Enables TLS for secure communication |
| `--volume jenkins-data` | Shares the Jenkins home directory between both containers |

### Step 3 — Build a custom Jenkins image

A custom Jenkins image was built to include the Docker CLI and the Blue Ocean plugin. The following `Dockerfile` was used:
```dockerfile
FROM jenkins/jenkins:2.541.2-jdk17
USER root
RUN apt-get update && apt-get install -y lsb-release
RUN curl -fsSLo /usr/share/keyrings/docker-archive-keyring.asc \
  https://download.docker.com/linux/debian/gpg
RUN echo "deb [arch=amd64 signed-by=/usr/share/keyrings/docker-archive-keyring.asc] \
  https://download.docker.com/linux/debian bookworm stable" > /etc/apt/sources.list.d/docker.list
RUN apt-get update && apt-get install -y docker-ce-cli
USER jenkins
RUN jenkins-plugin-cli --plugins "blueocean docker-workflow"
```

Build the image:
```bash
docker build -t myjenkins-blueocean:2.541.2-1 .
```

### Step 4 — Run the Jenkins container

The Jenkins container is connected to the same network and configured to use the `jenkins-docker` container as its Docker daemon:
```bash
docker run --name jenkins-blueocean --restart=on-failure --detach \
  --network jenkins \
  --env DOCKER_HOST=tcp://docker:2376 \
  --env DOCKER_CERT_PATH=/certs/client \
  --env DOCKER_TLS_VERIFY=1 \
  --volume jenkins-data:/var/jenkins_home \
  --volume jenkins-docker-certs:/certs/client:ro \
  --publish 8080:8080 --publish 50000:50000 \
  myjenkins-blueocean:2.541.2-1
```

![alt text](imagens/containers.png)

| Flag | Description |
|---|---|
| `--env DOCKER_HOST=tcp://docker:2376` | Points Jenkins to the dind container as the Docker daemon |
| `--env DOCKER_CERT_PATH` | Path to the TLS certificates for secure communication |
| `--volume jenkins-data` | Persists Jenkins configuration and job data |


Jenkins is then accessible at **http://localhost:8080**.

![alt text](imagens/jenkins.png)

---

## 2.2 Unit Tests

Before running the pipelines, unit tests were added to the project to ensure the **Test** stage had something to execute and report.


### Spring Boot Application

A unit test was added to the `tut-basic-gradle` project at `src/test/java/com/greglturnquist/payroll/EmployeeTest.java`:
```java
package com.greglturnquist.payroll;

import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.*;

class EmployeeTest {

    @Test
    void randomTest() {
        int expected = 2;
        int real = 1 + 1;
        assertEquals(expected, real);
    }
}
```

---

# 3. Pipeline — Spring Boot Application

## Description

This pipeline builds the `tut-basic-gradle` Spring Boot application, located in `CE2/tut-basic-gradle/`. It generates Javadoc, archives the WAR file, and publishes a Docker image to Docker Hub.

## 3.1 Dockerfile

A `Dockerfile` was created in `CE2/tut-basic-gradle/` to package the WAR file inside a Tomcat container. Tomcat was chosen because the application is packaged as a WAR file and requires a servlet container to run.
```dockerfile
FROM tomcat:10-jdk17

RUN rm -rf /usr/local/tomcat/webapps/*

COPY build/libs/*.war /usr/local/tomcat/webapps/ROOT.war

EXPOSE 8080

CMD ["catalina.sh", "run"]
```

| Instruction | Description |
|---|---|
| `FROM tomcat:10-jdk17` | Base image with Tomcat 10 and JDK 17 |
| `RUN rm -rf ...` | Removes the default Tomcat webapps to avoid conflicts |
| `COPY *.war ROOT.war` | Copies the generated WAR file as the root application |
| `EXPOSE 8080` | Exposes the Tomcat default port |
| `CMD ["catalina.sh", "run"]` | Starts the Tomcat server |

## 3.2 Jenkinsfile

The Jenkinsfile for the Spring Boot pipeline is structured as follows:
 
### Agent
```groovy
agent {
    docker {
        image 'gradle:7.6.4-jdk11'
        args '-u root -v /root/.gradle:/root/.gradle -v /var/run/docker.sock:/var/run/docker.sock --group-add 1001'
    }
}
```
 
Instead of running directly on the Jenkins node (`agent any`), the pipeline runs inside a `gradle:7.6.4-jdk11` Docker container. This ensures the build uses Java 11, which is compatible with the project. The Docker socket is mounted so that Docker commands can be executed from within the container.
 
The `--group-add 1001` argument grants the container permission to access the Docker socket. Without it, Docker commands inside the container fail with a `permission denied` error when trying to connect to `/var/run/docker.sock`. The GID `1001` matches the group that owns the Docker socket on the host — this value can be confirmed by running `stat -c '%g' /var/run/docker.sock` on the Jenkins host.
 
> **Note:** If Jenkins itself runs inside Docker (as in this setup), the Docker socket permissions on the host must also be set correctly. This can be done by running:
> ```bash
> docker exec -u root -it jenkins-blueocean chmod 666 /var/run/docker.sock
> ```
> Note that this fix does not survive a container restart and must be reapplied if the container is stopped and started again.
 
### Environment
```groovy
environment {
    IMAGE_NAME = "inesgiesteira1/tut_basic_demo"
}
```
 
A global environment variable `IMAGE_NAME` is defined to store the Docker Hub image name. Using an environment variable avoids hardcoding the image name in multiple places throughout the pipeline.
 
### Stage — Checkout
```groovy
stage('Checkout') {
    steps {
        echo 'Checking out source code from repository...'
        git branch: 'main', credentialsId: 'github-credentials',
            url: 'https://github.com/inesgiesteira/DevSecOps-25-26-1251997'
        echo 'Checkout complete!'
    }
}
```
 
Clones the repository from GitHub using the `github-credentials` credentials stored in Jenkins. The `branch: 'main'` parameter ensures the correct branch is checked out.
 
### Stage — Assemble
```groovy
stage('Assemble') {
    steps {
        echo 'Assembling the application...'
        dir('CE2/tut-basic-gradle') {
            sh './gradlew assemble'
        }
        echo 'Assemble complete!'
    }
}
```
 
Compiles the project and generates the WAR file using the `assemble` Gradle task. The `build` task is intentionally avoided because it also runs the tests, keeping the stages separated ensures a cleaner pipeline. The `dir()` block is used to navigate to the project subfolder inside the repository.
 
### Stage — Test
```groovy
stage('Test') {
    steps {
        echo 'Running unit tests...'
        dir('CE2/tut-basic-gradle') {
            sh './gradlew test'
            echo 'Publishing test results...'
            junit '**/build/test-results/test/*.xml'
        }
        echo 'Tests complete!'
    }
}
```
 
Runs the unit tests using the `test` Gradle task and publishes the results in Jenkins using the `junit` step. The test results are stored as XML files in `build/test-results/test/` and are displayed in the Jenkins UI under the **Tests** section of the build.
 
### Stage — Javadoc
```groovy
stage('Javadoc') {
    steps {
        echo 'Generating Javadoc...'
        dir('CE2/tut-basic-gradle') {
            sh './gradlew javadoc'
            echo 'Publishing Javadoc HTML report...'
            publishHTML(target: [
                reportDir: 'build/docs/javadoc',
                reportFiles: 'index.html',
                reportName: 'Javadoc',
                keepAll: true,
                alwaysLinkToLastBuild: true,
                allowMissing: false
            ])
        }
        echo 'Javadoc complete!'
    }
}
```
 
Generates the Javadoc HTML documentation using the `javadoc` Gradle task. The `publishHTML` step archives the generated HTML report in Jenkins, making it accessible directly from the build page under the **Javadoc** link.
 
### Stage — Archive
```groovy
stage('Archive') {
    steps {
        echo 'Archiving build artifacts...'
        dir('CE2/tut-basic-gradle') {
            archiveArtifacts artifacts: 'build/libs/*.war'
        }
        echo 'Archive complete!'
    }
}
```
 
Archives the generated WAR file in Jenkins using the `archiveArtifacts` step. The archived file is accessible from the build page under **Build Artifacts** and can be downloaded at any time.
 
### Stage — Publish Image
```groovy
stage('Publish Image') {
    steps {
        echo 'Building and publishing Docker image to Docker Hub...'
        dir('CE2/tut-basic-gradle') {
            sh 'which docker || (apt-get update && apt-get install -y docker.io)'
            withCredentials([usernamePassword(
                credentialsId: 'dockerhub-credentials',
                usernameVariable: 'DOCKERHUB_USER',
                passwordVariable: 'DOCKERHUB_PASS'
            )]) {
                sh "docker build -t ${IMAGE_NAME}:${env.BUILD_ID} ."
                sh "echo ${DOCKERHUB_PASS} | docker login -u ${DOCKERHUB_USER} --password-stdin"
                sh "docker push ${IMAGE_NAME}:${env.BUILD_ID}"
            }
        }
        echo 'Publish Image complete!'
    }
}
```
 
This stage builds a Docker image using the `Dockerfile` in the project folder, logs in to Docker Hub using the `dockerhub-credentials` credentials stored in Jenkins, and pushes the image. The image is tagged with `${env.BUILD_ID}` (the Jenkins build number), so each build produces a uniquely tagged image. Since the `gradle:7.6.4-jdk11` container does not include the Docker CLI, it is installed automatically if not found using `apt-get`.
 
The `withCredentials` block ensures the Docker Hub credentials are never exposed in plain text in the logs.
 
### Post Actions
 
```groovy
post {
    always {
        echo 'Logging out from Docker Hub...'
        node('') {
            sh 'docker logout || true'
        }
        echo 'Pipeline finished!'
    }
    success {
        mail(
            to: '1251997@isep.ipp.pt',
            subject: " BUILD SUCCESS: ${env.JOB_NAME} #${env.BUILD_NUMBER}",
            body: "The pipeline ${env.JOB_NAME} completed successfully.\nBuild: #${env.BUILD_NUMBER}\nDetails: ${env.BUILD_URL}"
        )
    }
    failure {
        mail(
            to: '1251997@isep.ipp.pt',
            subject: " BUILD FAILED: ${env.JOB_NAME} #${env.BUILD_NUMBER}",
            body: "The pipeline ${env.JOB_NAME} has failed.\nBuild: #${env.BUILD_NUMBER}\nDetails: ${env.BUILD_URL}\nPlease check the console output for details."
        )
    }
}
```
 
The `post` block defines actions that run after all stages complete, regardless of the result.
 
- **`always`** — logs out from Docker Hub after every build. The `sh` step is wrapped in a `node('')` block because when the pipeline agent (Docker container) fails to start or has already been torn down, the `post` block runs without an active node context. Without the `node('')` wrapper, the `sh` step would fail with a `MissingContextVariableException`.
- **`success`** — sends an email notification to `1251997@isep.ipp.pt` when the pipeline completes successfully.
- **`failure`** — sends an email notification when the pipeline fails, including a link to the build page for debugging.
 
Email notifications are sent using the `mail` step, which relies on the SMTP server configured in **Manage Jenkins → System → E-mail Notification**.
 
---


## 3.3 Credentials

To allow Jenkins to access private resources — the GitHub repository and Docker Hub — credentials were configured in Jenkins under **Manage Jenkins → Credentials → System → Global credentials**.

Two sets of credentials were created:

### GitHub Credentials

| Field | Value |
|---|---|
| Kind | Username with password |
| Username | `inesgiesteira` |
| Password | Personal Access Token (PAT) generated on GitHub |
| ID | `github-credentials` |

A **Personal Access Token (PAT)** was used instead of a password because GitHub no longer supports password authentication for Git operations. The PAT was generated on GitHub under **Settings → Developer settings → Personal access tokens → Tokens (classic)** with the `repo` scope.

The `github-credentials` ID is referenced in the Jenkinsfile:
```groovy
git branch: 'main', credentialsId: 'github-credentials',
    url: 'https://github.com/inesgiesteira/DevSecOps-25-26-1251997'
```

### Docker Hub Credentials

| Field | Value |
|---|---|
| Kind | Username with password |
| Username | `inesgiesteira1` |
| Password | Docker Hub password |
| ID | `dockerhub-credentials` |

The `dockerhub-credentials` ID is referenced in the Jenkinsfile using `withCredentials`, which injects the username and password as environment variables without exposing them in the logs:
```groovy
withCredentials([usernamePassword(
    credentialsId: 'dockerhub-credentials',
    usernameVariable: 'DOCKERHUB_USER',
    passwordVariable: 'DOCKERHUB_PASS'
)]) {
    sh "echo ${DOCKERHUB_PASS} | docker login -u ${DOCKERHUB_USER} --password-stdin"
}
```

![alt text](imagens/credentials.png)

# 4. Build Pipeline

## 4.1 Jenkins Job Configuration

To run a pipeline from a repository, a new Jenkins Job of type **Pipeline** must be created and configured to read the `Jenkinsfile` from the repository (Pipeline script from SCM).

The steps to create the Job are:

1. Go to **New Item** on the Jenkins dashboard
2. Enter the name `tut-basic-gradle`
3. Select **Pipeline** and click **OK**
4. In the **Pipeline** section:
   - Definition: **Pipeline script from SCM**
   - SCM: **Git**
   - Repository URL: `https://github.com/inesgiesteira/DevSecOps-25-26-1251997`
   - Credentials: `github-credentials`
   - Branch: `*/main`
   - Script Path: `CE2/tut-basic-gradle/Jenkinsfile`
5. Click **Save** → **Build Now**

## 4.2 Pipeline — Spring Boot Application

This pipeline builds the `tut-basic-gradle` Spring Boot application. It includes six stages:
 
| Stage | Description |
|---|---|
| **Checkout** | Clones the repository from GitHub using `github-credentials` |
| **Assemble** | Compiles the project and generates the WAR file using `./gradlew assemble` |
| **Test** | Runs unit tests and publishes the results in Jenkins using the `junit` step |
| **Javadoc** | Generates Javadoc and publishes the HTML report in Jenkins using `publishHTML` |
| **Archive** | Archives the generated `.war` file in Jenkins |
| **Publish Image** | Builds a Docker image with Tomcat and the WAR file, and pushes it to Docker Hub |
| **Post Actions** | Logs out from Docker Hub and sends an email notification on success or failure |
 
The full Jenkinsfile and a detailed explanation of each stage are provided in the section above.

## 4.3 Pipeline - Build Now

After saving the Job configuration, the pipeline can be triggered by clicking **Build Now** on the Jenkins dashboard.

![alt text](imagens/buildNow.png)

Jenkins will then:

1. Clone the repository and read the `Jenkinsfile`
2. Pull the `gradle:7.6.4-jdk11` Docker image to use as the build agent
3. Execute each stage sequentially

The progress of the build can be monitored in real time by clicking on the build number and selecting **Console Output**.

![alt text](imagens/consoleOutput.png)


### Stage View

After the build completes, the **Stage View** shows the result of each stage and the time taken:

![alt text](imagens/stages.png)

### Build Artifacts

The following artifacts are available after a successful build:

- **WAR file** — accessible under **Build Artifacts** on the build page


![alt text](imagens/buildArtifact.png)

- **Javadoc** — accessible under the **Javadoc** link on the build page

![alt text](imagens/javadoc1.png)
![alt text](imagens/javadoc2.png)

- **Test results** — accessible under the **Tests** section on the build page

![alt text](imagens/Test1.png)
![alt text](imagens/test2.png)

- **Docker image** — published to Docker Hub at `inesgiesteira1/tut_basic_demo`

![alt text](imagens/DOCKERHUB.png)

- **Email Notifications**
 
After the pipeline finishes, an email notification is automatically sent to `1251997@isep.ipp.pt` with the build result:
 
- **On success** — the subject line shows BUILD SUCCESS with the job name and build number, and the body includes a link to the build page.
- **On failure** — the subject line shows  BUILD FAILED, and the body includes the build URL so the failure can be investigated quickly.
 
![alt text](imagens/confirmacaoEmail.png)

 



