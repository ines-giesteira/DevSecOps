# Technical Report: Configuration Management with Ansible (CE1)

## Table of Contents

1. [Project Overview](#1-project-overview)
2. [Introduction to Ansible](#2-introduction-to-ansible)
3. [Project Structure & Organization](#3-project-structure--organization)
4. [Infrastructure as Code: The Vagrantfile](#4-infrastructure-as-code-the-vagrantfile)
   - 4.1 [Global Python 3 Provisioner](#global-python-3-provisioner)
   - 4.2 [Multi-Machine Orchestration](#multi-machine-orchestration)
   - 4.3 [Bootstrapping the Control Node](#bootstrapping-the-control-node)
   - 4.4 [Network Isolation](#network-isolation)
5. [Infrastructure as Code: The Ansible Inventory](#5-infrastructure-as-code-the-ansible-inventory)
   - 5.1 [Host Groups](#host-groups)
   - 5.2 [Authentication](#authentication)
   - 5.3 [Global SSH Options](#global-ssh-options)
   - 5.4 [Relationship with the Vagrantfile](#relationship-with-the-vagrantfile)
6. [Infrastructure as Code: The Ansible Configuration](#6-infrastructure-as-code-the-ansible-configuration)
   - 6.1 [Default Settings](#default-settings)
   - 6.2 [SSH Connection Settings](#ssh-connection-settings)
   - 6.3 [Relationship with the Rest of the Project](#relationship-with-the-rest-of-the-project)
7. [Infrastructure as Code: The Main Playbook](#7-infrastructure-as-code-the-main-playbook)
   - 7.1 [Execution Order](#execution-order)
   - 7.2 [`import_playbook` vs `include_playbook`](#import_playbook-vs-include_playbook)
   - 7.3 [Relationship with the Rest of the Project](#relationship-with-the-rest-of-the-project-1)
8. [Ansible Playbook: The Control Node (`playbookAnsible.yaml`)](#8-ansible-playbook-the-control-node-playbookyaml)
   - 8.1 [Role: `build_app`](#role-build_app)
     - Stage 1 — [Install Dependencies](#stage-1--install-dependencies)
     - Stage 2 — [Clone and Build the Application](#stage-2--clone-and-build-the-application)
     - Stage 3 — [Stage the Build Artefact](#stage-3--stage-the-build-artefact)
9. [Ansible Playbook: The Database Server (`playbookH2.yaml`)](#9-ansible-playbook-the-database-server-playbookh2yaml)
   - 9.1 [Role: `h2_database`](#role-h2_database)
     - Stage 1 — [Install the Java Runtime](#stage-1--install-the-java-runtime)
     - Stage 2 — [Download and Stage H2](#stage-2--download-and-stage-h2)
     - Stage 3 — [Register as a systemd Service](#stage-3--register-as-a-systemd-service)
   - 9.2 [Port Exposure and the Vagrantfile](#port-exposure-and-the-vagrantfile)
10. [Ansible Playbook: The Application Server (`playbookAPP.yml`)](#10-ansible-playbook-the-application-server-playbookappyml)
    - 10.1 [Role: `deploy_app`](#role-deploy_app)
      - Stage 1 — [Install Dependencies](#stage-1--install-dependencies-1)
      - Stage 2 — [Deploy the WAR File](#stage-2--deploy-the-war-file)
      - Stage 3 — [Verify Deployment](#stage-3--verify-deployment)
    - 10.2 [Handler: Restart Tomcat](#handler-handlersmainyaml)
11. [Demonstration & Validation Guide](#11-demonstration--validation-guide)
    - 11.1 [Prerequisites](#111-prerequisites)
    - 11.2 [Copying SSH Keys to the Control Node](#112-copying-ssh-keys-to-the-control-node)
    - 11.3 [Running the Main Playbook](#113-running-the-main-playbook)
    - 11.4 [Tomcat Accessible from Host](#114-tomcat-accessible-from-host)
    - 11.5 [H2 Web Console Accessible from Host](#115-h2-web-console-accessible-from-host)
    - 11.6 [Successful Connection from the Web Application to H2](#116-successful-connection-from-the-web-application-to-h2)
    - 11.7 [Idempotent Execution — Running Playbooks Twice](#117-idempotent-execution--running-playbooks-twice)

---

## 1. Project Overview
This project demonstrates the automation of a software deployment lifecycle using **Ansible** and **Vagrant**. The objective is to provision a multi-node environment where the build process is centralized on a control node, and the application is deployed to a remote managed web server with a dedicated database backend.

### Infrastructure Components
* **Ansible (Control Node):** `192.168.56.10` - Handles orchestration and application compilation.
* **H2 (Database Node):** `192.168.56.11` - Runs the H2 Database engine.
* **App (Web Server Node):** `192.168.56.12` - Runs Apache Tomcat to host the application.

---

## 2. Introduction to Ansible
For this project, **Ansible** was chosen as the primary Configuration Management tool. It is an open-source automation engine that simplifies complex orchestration through:

* **Agentless Architecture:** Ansible connects to managed nodes via standard **SSH**, requiring no proprietary software installation on the target machines.
* **Declarative Language (YAML):** Configurations are written in human-readable YAML, focusing on the "final state" of the system rather than procedural steps.
* **Idempotency:** A core feature that ensures tasks are only executed if the system is not already in the desired state, preventing unnecessary changes and side effects.
* **Modular Roles:** Tasks are organized into independent roles (`build_app`, `h2_database`, `deploy_app`), promoting reusability and clean code structure.

---

## 3. Project Structure & Organization

![alt text](imagens/tree.png)

#### 1. The Inventory (`inventory/hosts`)
The inventory folder acts as the "address book" for your infrastructure.
* It contains the IP addresses for the **ansible**, **app**, and **h2** nodes.
* It stores connection variables, such as the `ansible_user` and the `ansible_ssh_private_key_file` paths.

#### 2. The Roles Directory (`roles/`)
Roles are the most important part of your structure because they break down complex tasks into smaller, manageable pieces.
* **`build_app`**: This role is dedicated to the **Control Node**. It handles the installation of Java/Git and executes the Gradle build to create the `.war` file.
* **`h2_database`**: This role isolates the database logic. It ensures the H2 engine is installed and running as a service on the dedicated DB node.
* **`deploy_app`**: This role manages the web server.
    * **`tasks/main.yaml`**: Contains the steps to install Tomcat and copy the artifact.
    * **`handlers/main.yaml`**: Contains the "reactive" logic. For example, it only restarts Tomcat if a new `.war` file is actually deployed, which is a key part of **idempotency**.

#### 3. Individual Playbooks (`playbooks/`)
You have created specific entry points for each machine: `playbookAnsible.yaml`, `playbookAPP.yml`, and `playbookH2.yaml`.
* These files are "thin"—they don't contain the actual commands.
* Instead, they simply map a **Host Group** (from your inventory) to a **Role**. This keeps your logic clean and organized.

#### 4. The Master Orchestrator (`playbookMAIN.yaml`)
This file is the "Start Button" for your entire pipeline.
* It uses `import_playbook` to call the other playbooks in the correct order: first the build, then the database, then the deployment.
* This ensures that the `.war` file exists on the **ansible** machine before the **app** machine tries to pull it.

#### 5. Project Configuration (`ansible.cfg`)
Located at the root, this file saves you from typing long commands.
* It tells Ansible exactly where to find your roles and your inventory file by default.
* It also handles SSH behavior, such as automatically accepting new host keys to prevent the automation from hanging.

---

## 4. Infrastructure as Code: The Vagrantfile

The **Vagrantfile** located at the root of the project is the "blueprint" for the entire virtual infrastructure. It defines the hardware and network requirements for the three nodes before Ansible even begins to run. It uses **Vagrant API version 2** and the `bento/ubuntu-22.04` base box across all machines.
```ruby
Vagrant.configure("2") do |config|
  config.vm.box = "bento/ubuntu-22.04"
```

#### Global Python 3 Provisioner
A **global shell provisioner** — defined at the top level of the config block, immediately after the base box declaration — runs on **all three VMs** before any machine-specific provisioning takes place. Its sole purpose is to install Python 3, which is a hard dependency for Ansible's SSH-based task execution on managed nodes.
```ruby
  config.vm.provision "shell", inline: <<-SHELL
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -y
    apt-get install --yes python3
  SHELL
```

The use of `DEBIAN_FRONTEND=noninteractive` throughout all provisioners suppresses interactive prompts, ensuring the entire boot sequence is fully non-interactive and safe for automation pipelines.

#### Multi-Machine Orchestration
The file is configured to provision three distinct virtual machines simultaneously, each with a statically assigned IP on the `192.168.56.0/24` private subnet:

* **ansible**: Defined with IP `192.168.56.10`. This node is designated as the control node. It mounts the project root as a synced folder (`"." → "/vagrant"`), making playbooks and inventory files immediately available inside the VM. It exposes no forwarded ports, as it does not serve any application — it only needs to reach the other VMs over the private network.
* **h2**: Defined with IP `192.168.56.11`. Isolated for database services. Exposes guest port `8082` to host port `8082`.
* **app**: Defined with IP `192.168.56.12`. Designated for the web server and application deployment. Exposes guest port `8080` to host port `8080`.
```ruby
  config.vm.define "h2" do |h2|
    h2.vm.hostname = "h2"
    h2.vm.network "private_network", ip: "192.168.56.11"
    h2.vm.network "forwarded_port", guest: 8082, host: 8082
  end

  config.vm.define "app" do |app|
    app.vm.hostname = "app"
    app.vm.network "private_network", ip: "192.168.56.12"
    app.vm.network "forwarded_port", guest: 8080, host: 8080
  end

  config.vm.define "ansible" do |ansible|
    ansible.vm.hostname = "ansible"
    ansible.vm.network "private_network", ip: "192.168.56.10"
    ansible.vm.synced_folder ".", "/vagrant"
  end
```

#### Bootstrapping the Control Node
The `Vagrantfile` includes a shell provisioning block specifically for the **ansible** machine. This block automates the initial installation of Ansible itself by adding the official `ppa:ansible/ansible` PPA — guaranteeing an up-to-date release rather than the stale version bundled in Ubuntu's default repositories.
```ruby
    ansible.vm.provision "shell", inline: <<-SHELL
      export DEBIAN_FRONTEND=noninteractive
      apt-get install --yes --no-install-recommends apt-utils
      apt-get install --yes software-properties-common
      apt-add-repository --yes ppa:ansible/ansible
      apt-get update -y
      apt-get install --yes ansible
    SHELL
  end

end
```

 Vagrant uses a simple shell script to install Ansible, so that Ansible can then take over and perform the complex configuration of the rest of the cluster.

#### Network Isolation
The use of a **Private Network** (the `192.168.56.x` range, declared via `"private_network"`) ensures that communication between the H2 database and the Tomcat server happens over a secure, isolated channel, mimicking a real-world production environment. None of this traffic is exposed externally — only the specific application ports (`8080`, `8082`) are selectively forwarded to the host machine for development access.

---
## 5. Infrastructure as Code: The Ansible Inventory

The **`hosts`** file located at the root of the project is the Ansible inventory — the definitive list of all managed nodes and the credentials required to reach them. It tells the Ansible control node exactly which machines exist, how to connect to them, and which group each one belongs to.
```ini
[ansible]
192.168.56.10 ansible_user=vagrant ansible_ssh_private_key_file=~/.vagrant_keys/ansible/private_key

[app]
192.168.56.12 ansible_user=vagrant ansible_ssh_private_key_file=~/.vagrant_keys/app/private_key

[h2]
192.168.56.11 ansible_user=vagrant ansible_ssh_private_key_file=~/.vagrant_keys/h2/private_key
```

#### Host Groups
The inventory is divided into three groups, each mapping directly to one of the virtual machines defined in the Vagrantfile:

* **`[ansible]`** — The control node at `192.168.56.10`. Including it in the inventory allows Ansible to target itself if needed, for example to validate connectivity or run local tasks.
* **`[app]`** — The application server at `192.168.56.12`. This is the target for web server and Tomcat deployment playbooks.
* **`[h2]`** — The database server at `192.168.56.11`. This is the target for H2 database installation and configuration playbooks.

#### Authentication
Every host entry shares the same two connection parameters:

* **`ansible_user=vagrant`** — Ansible connects as the `vagrant` user, the default unprivileged user created by Vagrant on every machine.
* **`ansible_ssh_private_key_file`** — Rather than relying on a password, authentication is handled exclusively via SSH private keys. Each VM has its own dedicated key stored in the host machine's `~/.vagrant_keys/<hostname>/private_key` path, keeping credentials isolated per node.
```ini
ansible_ssh_private_key_file=~/.vagrant_keys/app/private_key
```

#### Global SSH Options
A `[all:vars]` block applies a shared configuration variable to every host in the inventory:
```ini
[all:vars]
ansible_ssh_common_args='-o StrictHostKeyChecking=no'
```

`StrictHostKeyChecking=no` instructs SSH to automatically accept the host fingerprint of any machine it connects to for the first time, bypassing the manual confirmation prompt. This is essential in a Vagrant environment where VMs are frequently destroyed and recreated — their host keys change each time, which would otherwise cause SSH to refuse the connection.

#### Relationship with the Vagrantfile
The IPs defined in this inventory file are a direct mirror of those declared in the Vagrantfile. This alignment is intentional and critical — if either file is changed without updating the other, Ansible will be unable to locate its managed nodes.

| Group | Inventory IP | Vagrantfile IP | Match |
|-------|-------------|----------------|-------|
| `[ansible]` | `192.168.56.10` | `192.168.56.10` | ✔ |
| `[app]` | `192.168.56.12` | `192.168.56.12` | ✔ |
| `[h2]` | `192.168.56.11` | `192.168.56.11` | ✔ |

---

### 6. Infrastructure as Code: The Ansible Configuration

The **`ansible.cfg`** file is the runtime configuration for the Ansible control node. It defines the default behaviours and paths that Ansible uses every time it executes a playbook, eliminating the need to pass flags or options manually on the command line. It is divided into two sections: `[defaults]` for general settings and `[ssh_connection]` for connection-specific behaviour.
```ini
[defaults]
inventory = /vagrant/ansible/inventory/hosts
remote_user = vagrant
interpreter_python = /usr/bin/python3
roles_path = /vagrant/ansible/roles

[ssh_connection]
ssh_args = -o StrictHostKeyChecking=accept-new
```

#### Default Settings

**`inventory`** points Ansible to the `hosts` inventory file discussed in the previous section. The path `/vagrant/ansible/inventory/hosts` maps directly to the synced folder declared in the Vagrantfile (`"." → "/vagrant"`), meaning the inventory file on the host machine is read from inside the `ansible` VM without any manual copying.

**`remote_user`** sets `vagrant` as the default SSH user for all managed nodes, consistent with the `ansible_user=vagrant` entries defined in the inventory file. Declaring it here at the config level avoids having to repeat it per host or per playbook.

**`interpreter_python`** explicitly sets the Python interpreter path to `/usr/bin/python3` on all managed nodes. This is a direct consequence of the global provisioner in the Vagrantfile — since Python 3 was installed via `apt-get install --yes python3` on every VM, Ansible is told exactly where to find it, preventing auto-discovery warnings on Ubuntu 22.04.

**`roles_path`** tells Ansible where to look for reusable roles. The path `/vagrant/ansible/roles` again leverages the synced folder, so any roles developed on the host machine are instantly available to the control node without any file transfer.
```ini
inventory = /vagrant/ansible/inventory/hosts
roles_path  = /vagrant/ansible/roles
```

#### SSH Connection Settings
```ini
[ssh_connection]
ssh_args = -o StrictHostKeyChecking=accept-new
```

`StrictHostKeyChecking=accept-new` instructs SSH to automatically trust and save the fingerprint of any host it has not seen before, while still rejecting connections to hosts whose fingerprint has changed unexpectedly. This is a slightly stricter alternative to the `StrictHostKeyChecking=no` used in the inventory file — the inventory disables all host key checks globally, whereas the config applies `accept-new` at the Ansible level as a sensible default for first-time connections in a local development environment.

#### Relationship with the Rest of the Project

The `ansible.cfg` acts as the **glue** between the Vagrantfile and the inventory. Every path it references (`/vagrant/...`) only exists because the Vagrantfile mounts the project directory into the `ansible` VM. Every connection parameter it sets (`remote_user`, `interpreter_python`, `ssh_args`) is consistent with the provisioning decisions made in both the Vagrantfile and the `hosts` inventory. The three files form a coherent, mutually dependent stack:

| Setting in `ansible.cfg` | Defined by |
|--------------------------|------------|
| `/vagrant` base path | `synced_folder ".", "/vagrant"` in Vagrantfile |
| `remote_user = vagrant` | `ansible_user=vagrant` in `hosts` inventory |
| `interpreter_python = /usr/bin/python3` | Global `apt-get install python3` provisioner in Vagrantfile |
| `StrictHostKeyChecking=accept-new` | Mirrors `StrictHostKeyChecking=no` in `hosts` inventory |

----
## 7. Infrastructure as Code: The Main Playbook

The **`playbookMAIN.yaml`** file is the single entry point for the entire Ansible automation. Rather than containing tasks directly, it acts as an **orchestrator** — importing and sequencing three dedicated playbooks, each responsible for one node in the cluster. Running this one file is enough to fully provision the entire infrastructure from scratch.
```yaml
---
- name: Build application on ansible machine
  import_playbook: playbooks/playbookAnsible.yaml

- name: Provision h2 machine
  import_playbook: playbooks/playbookH2.yaml

- name: Provision app machine
  import_playbook: playbooks/playbookAPP.yml
```

#### Execution Order
The playbooks are imported and executed **sequentially**, top to bottom. This order is deliberate and not interchangeable:

1. **`playbookAnsible.yaml`** — Runs first on the control node itself. This step typically handles tasks such as compiling the application or preparing artefacts that will later be distributed to the other nodes. It must complete before the target nodes can be provisioned.
2. **`playbookH2.yaml`** — Runs second, provisioning the database node. Configuring the data layer before the application layer ensures the H2 service is ready and accepting connections by the time the `app` node is set up.
3. **`playbookAPP.yml`** — Runs last, deploying the web server and application to the `app` node. By this point, both the build artefacts (from step 1) and the database (from step 2) are guaranteed to be in place.

#### `import_playbook` vs `include_playbook`
The file uses `import_playbook`, which is a **static** import. This means all three playbooks are parsed and loaded at startup before any task runs, rather than being loaded dynamically at runtime. This makes the execution plan fully predictable and allows Ansible to validate the entire chain upfront, catching errors in any of the three files before execution begins.

#### Relationship with the Rest of the Project
This file is the natural endpoint of the entire infrastructure stack. Every configuration decision made in the preceding files leads to this moment:

| Prerequisite | Provided by |
|---|---|
| Ansible installed on the control node | Shell provisioner in the Vagrantfile |
| Python 3 available on all nodes | Global provisioner in the Vagrantfile |
| Node IPs and SSH credentials | `hosts` inventory file |
| Inventory path, roles path, remote user | `ansible.cfg` configuration file |
| **Full cluster provisioning** | **`playbookMAIN.yaml`** |

---

## 8. Ansible Playbook: The Control Node (`playbookAnsible.yaml`)

The **`playbookAnsible.yaml`** is the first playbook imported by `playbookMAIN.yaml`. It targets the `ansible` control node and is responsible for building the application from source before any other node is provisioned. Rather than defining tasks inline, it delegates all work to a dedicated role: **`build_app`**.
```yaml
---
- name: Provision ansible machine
  hosts: ansible
  become: yes

  roles:
    - build_app
```

`become: yes` grants the role escalated privileges (`sudo`), which is required for installing system packages via `apt`.

---

### Role: `build_app` (`roles/build_app/tasks/main.yaml`)

The `build_app` role contains all the tasks that run on the control node. Its responsibilities fall into three sequential stages: **installing dependencies**, **cloning and building the project**, and **staging the build artefact**.
```yaml
---
- name: Install required packages
  apt:
    name:
      - git
      - openjdk-11-jdk
    state: present
    update_cache: yes
```

#### Stage 1 — Install Dependencies
The role begins by ensuring two system packages are present via `apt`:

* **`git`** — required to clone the source repository in the next stage.
* **`openjdk-11-jdk`** — the Java 11 Development Kit required to compile and build the Gradle project.

`update_cache: yes` ensures the apt package index is refreshed before installation, equivalent to running `apt-get update` first.

#### Stage 2 — Clone and Build the Application
With dependencies in place, the role clones the source repository and compiles the application into a deployable WAR file.
```yaml
- name: Check if project already cloned
  stat:
    path: /vagrant/ansible/tut-basic-gradle
  register: repo_stat

- name: Clone Gradle project
  git:
    repo: https://bitbucket.org/pssmatos/tut-basic-gradle.git
    dest: /vagrant/ansible/tut-basic-gradle
    force: yes
  when: not repo_stat.stat.exists
```

A `stat` check is performed before cloning — if the project directory already exists, the clone task is skipped via the `when` condition. This makes the role **idempotent**: safe to re-run without overwriting an existing checkout.
```yaml
- name: Make gradlew executable
  file:
    path: /vagrant/ansible/tut-basic-gradle/gradlew
    mode: '0755'

- name: Check if WAR already exists
  stat:
    path: /vagrant/ansible/tut-basic-gradle/build/libs/basic-0.0.1-SNAPSHOT.war
  register: war_stat

- name: Build WAR file
  command:
    cmd: ./gradlew bootWar
    chdir: /vagrant/ansible/tut-basic-gradle
  when: not war_stat.stat.exists
```

The `gradlew` wrapper is made executable before use, since file permissions are not preserved by Git by default. A second `stat` check guards the build step — if the WAR file already exists, `./gradlew bootWar` is skipped, avoiding unnecessary recompilation on subsequent runs.

#### Stage 3 — Stage the Build Artefact
Once the WAR is built, it is copied to a dedicated output directory shared via the synced folder.
```yaml
- name: Ensure build output folder exists
  file:
    path: /vagrant/ansible/build
    state: directory

- name: Copy WAR to build folder
  copy:
    src: /vagrant/ansible/tut-basic-gradle/build/libs/basic-0.0.1-SNAPSHOT.war
    dest: /vagrant/ansible/build/basic-0.0.1-SNAPSHOT.war
    remote_src: yes
```

The destination path `/vagrant/ansible/build/` is inside the synced folder, meaning the compiled WAR file is immediately accessible on the host machine and — critically — available to subsequent playbooks that will deploy it to the `app` node. `remote_src: yes` tells Ansible that both the source and destination paths are on the remote machine itself, not on the control host.

### Summary of Artefact Flow

| Step | Task | Output |
|------|------|--------|
| 1 | Install `git` + `openjdk-11-jdk` | Build environment ready |
| 2 | Clone repository | `/vagrant/ansible/tut-basic-gradle/` |
| 3 | `./gradlew bootWar` | `build/libs/basic-0.0.1-SNAPSHOT.war` |
| 4 | Copy to staging dir | `/vagrant/ansible/build/basic-0.0.1-SNAPSHOT.war` |

## 9. Ansible Playbook: The Database Server (`playbookH2.yaml`)

The **`playbookH2.yaml`** is the second playbook imported by `playbookMAIN.yaml`. It targets the `h2` node and is responsible for installing the H2 database engine, registering it as a persistent system service, and starting it. All work is delegated to the **`h2_database`** role.
```yaml
---
- name: Provision h2 machine
  hosts: h2
  become: yes

  roles:
    - h2_database
```

`become: yes` grants the role `sudo` privileges, required for installing packages, writing to `/etc/systemd/system/`, and managing system services.

---

### Role: `h2_database` (`roles/h2_database/tasks/main.yaml`)

The role's tasks fall into three sequential stages: **installing the runtime**, **downloading and configuring H2**, and **registering and starting the service**.

#### Stage 1 — Install the Java Runtime
```yaml
- name: Install required packages
  apt:
    name:
      - openjdk-17-jdk
    state: present
    update_cache: yes
```

Unlike the `app` and `ansible` nodes which use **Java 11**, the H2 node installs **OpenJDK 17**. H2 version 2.2.x requires Java 11 as a minimum, and Java 17 is chosen here as the current LTS release, providing a more modern and long-term-supported runtime for the database process.

#### Stage 2 — Download and Stage H2
```yaml
- name: Ensure /opt/h2 directory exists
  file:
    path: /opt/h2
    state: directory

- name: Download H2 database
  get_url:
    url: https://repo1.maven.org/maven2/com/h2database/h2/2.2.224/h2-2.2.224.jar
    dest: /opt/h2/h2.jar
```

H2 is distributed as a single self-contained JAR file, so no package manager or extraction step is needed. The `get_url` task downloads version **2.2.224** directly from Maven Central into `/opt/h2/h2.jar`. Using `/opt` follows the Linux convention for third-party, self-contained software not managed by the system package manager.

#### Stage 3 — Register as a systemd Service

Rather than running H2 as a foreground process, the role registers it as a proper **systemd service**, making it persistent, restartable, and manageable with standard `systemctl` commands.
```yaml
- name: Create H2 systemd service file
  copy:
    dest: /etc/systemd/system/h2.service
    content: |
      [Unit]
      Description=H2 Database
      After=network.target

      [Service]
      ExecStart=/usr/bin/java -cp /opt/h2/h2.jar org.h2.tools.Server \
        -tcp -tcpAllowOthers -tcpPort 9092 \
        -web -webAllowOthers -webPort 8082 \
        -ifNotExists -baseDir /root
      Restart=always
      User=root

      [Install]
      WantedBy=multi-user.target
```

The `ExecStart` command launches H2 in **server mode** with two interfaces enabled simultaneously:

| Interface | Flag | Port | Purpose |
|-----------|------|------|---------|
| TCP server | `-tcp -tcpAllowOthers` | `9092` | JDBC connections from the `app` node |
| Web console | `-web -webAllowOthers` | `8082` | Browser-based admin UI, forwarded to the host via Vagrantfile |

* **`-tcpAllowOthers`** and **`-webAllowOthers`** permit connections from hosts other than `localhost`, which is essential since the `app` node connects over the private network (`192.168.56.x`).
* **`-ifNotExists`** prevents H2 from throwing an error if the database file does not yet exist — it will be created on first connection.
* **`-baseDir /root`** sets the directory where H2 will store its database files.
* **`Restart=always`** ensures the service is automatically restarted if it crashes.
* **`After=network.target`** guarantees the network interfaces are up before H2 starts, preventing startup failures in the early boot sequence.
```yaml
- name: Reload systemd
  systemd:
    daemon_reload: yes

- name: Enable and start H2 service
  systemd:
    name: h2
    enabled: yes
    state: started
```

After writing the service file, `daemon_reload` is called to make systemd aware of the new unit. The service is then both **started immediately** and **enabled** so it survives VM reboots.

---

### Summary of Provisioning Flow

| Step | Task | Result |
|------|------|--------|
| 1 | Install `openjdk-17-jdk` | Java runtime available |
| 2 | Create `/opt/h2/` directory | Installation directory ready |
| 3 | Download `h2-2.2.224.jar` from Maven Central | H2 engine staged at `/opt/h2/h2.jar` |
| 4 | Write `/etc/systemd/system/h2.service` | Service unit registered |
| 5 | `daemon_reload` | systemd index updated |
| 6 | Enable and start `h2` service | H2 running on TCP `:9092` and web `:8082` |

### Port Exposure and the Vagrantfile

Port `8082` forwarded in the Vagrantfile maps directly to the `-webPort 8082` flag in the H2 `ExecStart` command, making the H2 web console accessible from the host machine's browser at `http://localhost:8082`. The TCP port `9092` is not forwarded — it is intentionally internal to the private network, accessible only by the `app` node over `192.168.56.x`.
```
Host machine                h2 VM (192.168.56.11)
  localhost:8082  ────────►  :8082  (H2 Web Console)
                             :9092  (JDBC — internal only)
                                ▲
                         app VM (192.168.56.12)
```
---

## 10. App Playbook: The Application Server (`playbookAPP.yml`)

The **`playbookAPP.yml`** is the third and final playbook imported by `playbookMAIN.yaml`. It targets the `app` node and is responsible for installing Tomcat, deploying the WAR file built in the previous stage, and verifying the application is live. All work is delegated to the **`deploy_app`** role.
```yaml
---
- name: Provision app machine
  hosts: app
  become: yes

  roles:
    - deploy_app
```

As with `playbookAnsible.yaml`, `become: yes` grants the role `sudo` privileges, required for installing packages and managing system services.

---

### Role: `deploy_app`

The `deploy_app` role is split into two files following the standard Ansible role structure: **`tasks/main.yaml`** defines what to do, and **`handlers/main.yaml`** defines what to do in response to a change event.

#### Tasks (`tasks/main.yaml`)

The role's tasks fall into three sequential stages: **installing dependencies**, **deploying the artefact**, and **verifying the deployment**.

##### Stage 1 — Install Dependencies
```yaml
- name: Install required packages
  apt:
    name:
      - openjdk-11-jdk
      - tomcat9
    state: present
    update_cache: yes

- name: Ensure Tomcat is enabled and running
  systemd:
    name: tomcat9
    enabled: yes
    state: started
```

Two packages are installed via `apt`:

* **`openjdk-11-jdk`** — the same Java 11 runtime used to build the application on the control node, ensuring version consistency at runtime.
* **`tomcat9`** — the application server that will serve the WAR file.

After installation, the `systemd` task both **starts** Tomcat immediately and **enables** it to start automatically on boot, making the service persistent across VM restarts.

##### Stage 2 — Deploy the WAR File
```yaml
- name: Deploy WAR file to Tomcat
  copy:
    src: /vagrant/ansible/build/basic-0.0.1-SNAPSHOT.war
    dest: /var/lib/tomcat9/webapps/basic-0.0.1-SNAPSHOT.war
    owner: tomcat
    group: tomcat
    mode: '0644'
  notify: Restart Tomcat
```

The WAR file is copied directly from `/vagrant/ansible/build/` — the staging directory populated by the `build_app` role in the previous playbook — into Tomcat's `webapps/` directory. Ownership is set to the `tomcat` system user and group, with read permissions (`0644`) appropriate for a deployed artefact.

The `notify: Restart Tomcat` directive means Tomcat is only restarted **if this task actually makes a change** (i.e. the WAR is new or updated). If the file is already present and unchanged, the restart is skipped, avoiding unnecessary downtime on subsequent runs.

##### Stage 3 — Verify Deployment
```yaml
- name: Wait for app to deploy
  wait_for:
    port: 8080
    delay: 5
    timeout: 60
```

After deploying the WAR, Ansible actively waits for port `8080` to become available before declaring the playbook complete. The task waits an initial `5` seconds (allowing Tomcat time to begin loading the application) and will retry for up to `60` seconds before failing. This ensures the playbook does not report success until the application is genuinely reachable.

#### Handler (`handlers/main.yaml`)
```yaml
- name: Restart Tomcat
  systemd:
    name: tomcat9
    state: restarted
```

The handler is triggered by the `notify` directive in the deploy task. It performs a full Tomcat service restart via `systemd`, forcing the application server to reload and unpack the newly deployed WAR. Handlers in Ansible run **once at the end of the play**, regardless of how many tasks notify them, preventing multiple redundant restarts.

---

### Summary of Deployment Flow

| Step | Task | Result |
|------|------|--------|
| 1 | Install `openjdk-11-jdk` + `tomcat9` | Runtime environment ready |
| 2 | Enable and start `tomcat9` service | Tomcat running and persistent |
| 3 | Copy WAR from `/vagrant/ansible/build/` | Artefact deployed to `webapps/` |
| 4 | Handler: Restart Tomcat | Application loaded by Tomcat |
| 5 | Wait for port `8080` | Deployment confirmed live |

---

## 11. Demonstration & Validation Guide

This section describes how to verify that the entire infrastructure is correctly provisioned and functioning. Four demonstration points must be confirmed: Tomcat accessibility, H2 Web Console accessibility, application-to-database connectivity, and idempotent playbook execution.

---

### 11.1 Prerequisites

Before running any demonstration, ensure the full environment has been provisioned from scratch by running the following command from the project root on the host machine:
```bash
vagrant up
```

Once the command completes, confirm all three VMs are running under the VMware Desktop provider:
```bash
vagrant status
```

![vagrant status output](imagens/vagrantstatus1.png)

The output confirms that `app`, `h2`, and `ansible` are all in a **running** state under the `vmware_desktop` provider. With all nodes up, SSH into the control node to begin provisioning.

---

### 11.2 Copying SSH Keys to the Control Node

Before executing the playbook, the Vagrant-generated SSH private keys must be copied from the shared folder into the `ansible` VM's home directory. This is required because the `hosts` inventory references the keys at `~/.vagrant_keys/<hostname>/private_key`.

From inside the `ansible` VM, run:
```bash
mkdir -p ~/.vagrant_keys/ansible ~/.vagrant_keys/app ~/.vagrant_keys/h2

cp /vagrant/.vagrant/machines/ansible/vmware_desktop/private_key ~/.vagrant_keys/ansible/private_key
cp /vagrant/.vagrant/machines/app/vmware_desktop/private_key     ~/.vagrant_keys/app/private_key
cp /vagrant/.vagrant/machines/h2/vmware_desktop/private_key      ~/.vagrant_keys/h2/private_key

chmod 600 ~/.vagrant_keys/ansible/private_key
chmod 600 ~/.vagrant_keys/app/private_key
chmod 600 ~/.vagrant_keys/h2/private_key
```

The `chmod 600` commands restrict key permissions to the owner only — SSH will refuse to use keys with looser permissions.

---

### 11.3 Running the Main Playbook

With keys in place, execute the main playbook from inside the `ansible` VM:
```bash
vagrant ssh ansible
export ANSIBLE_CONFIG=/vagrant/ansible/ansible.cfg
ansible-playbook ansible/playbookMAIN.yaml
```

The `export ANSIBLE_CONFIG` line explicitly points Ansible to the project's configuration file via the synced folder, ensuring the correct inventory path, roles path, and SSH settings are loaded.

The playbook runs sequentially across all three nodes. The terminal output below shows each stage as it executes:

**Stage 1 — Build application on the control node (`192.168.56.10`):**

![build_app playbook output](imagens/build_app.png)

All `build_app` tasks execute against `192.168.56.10`. Packages are installed (`changed`), the Gradle project is cloned (`changed`), the WAR is compiled (`changed`), and the artefact is copied to the staging directory (`changed`). The `stat`-guarded tasks — checking whether the project and WAR already exist — return `ok`, confirming the idempotency guards are active.

**Stage 2 — Provision the H2 database node (`192.168.56.11`):**

![h2_machine playbook output](imagens/h2_machine.png)

All `h2_database` tasks execute against `192.168.56.11`. Java 17 is installed, the `/opt/h2` directory is created, the H2 JAR is downloaded from Maven Central, and the systemd service file is written — all returning `changed` on a first run. The `daemon_reload` step returns `ok` as it is not a state-changing operation, and the H2 service is enabled and started (`changed`).

**Stage 3 — Deploy application to the app node (`192.168.56.12`):**

![app_machine playbook output](imagens/app_machine.png)

All `deploy_app` tasks execute against `192.168.56.12`. Packages are installed (`changed`), Tomcat is confirmed already running (`ok`), the WAR file is deployed (`changed`), and the `wait_for` task confirms port `8080` is accepting connections (`ok`). The `Restart Tomcat` handler fires at the end of the play (`changed`), triggered by the WAR deployment.

**Final PLAY RECAP:**

![play recap output](imagens/result.png)

The recap confirms a fully successful first run across all three hosts:

| Host | ok | changed | failed |
|------|----|---------|--------|
| `192.168.56.10` (ansible) | 9 | 5 | 0 |
| `192.168.56.11` (h2) | 7 | 5 | 0 |
| `192.168.56.12` (app) | 6 | 3 | 0 |

`failed=0` across all hosts confirms the entire provisioning chain completed without errors.

---

### 11.4 Tomcat Accessible from Host

**Expected URL:** `http://localhost:8080`

Port `8080` is forwarded from the `app` VM to the host machine in the Vagrantfile. Once `deploy_app` has completed and the `wait_for` task on port `8080` has passed, the application is reachable directly from the host browser.

Navigating to `http://localhost:8080` confirms that Tomcat 9 is installed, running, and serving requests from the `app` VM. The default Tomcat landing page — **"It works!"** — is the expected response at the root URL, indicating the service is up before the WAR context is accessed.

![Tomcat 9 default page accessible at localhost:8080](imagens/tomcat9running.png)

With Tomcat confirmed running, the deployed Spring Boot application can be accessed at its specific context path. Navigating to the `/api/employees` endpoint returns a JSON response, proving the WAR was successfully unpacked and the application is fully operational:

**Steps:**
1. Open a browser on the host machine.
2. Navigate to `http://localhost:8080/basic-0.0.1-SNAPSHOT/api/employees`.
3. A JSON response containing the `employees` resource collection should be returned.

![Spring Boot API endpoint returning employee data at localhost:8080](imagens/endpoints.png)

The response confirms the full application stack is functional on the `app` node: Tomcat 9 is serving the WAR, the Spring Boot context has loaded, and the REST API is responding with seeded data — including employee **Frodo Baggins** — accessible at `http://localhost:8080/basic-0.0.1-SNAPSHOT/api/employees/1`.

---
### 11.5 H2 Web Console Accessible from Host

**Expected URL:** `http://localhost:8082`

Port `8082` is forwarded from the `h2` VM to the host machine in the Vagrantfile. The H2 service is launched with the `-web -webAllowOthers -webPort 8082` flags, making the browser-based admin console available externally.

**Steps:**
1. Open a browser on the host machine.
2. Navigate to `http://localhost:8082`.
3. The H2 Web Console login page should load. Enter the following connection details:

| Field | Value |
|-------|-------|
| Driver Class | `org.h2.Driver` |
| JDBC URL | `jdbc:h2:tcp://192.168.56.11:9092/.jpadb` |
| User Name | `sa` |
| Password | *(leave blank)* |

The JDBC URL connects over TCP to the `h2` VM's private network address (`192.168.56.11`) on port `9092`, targeting the `.jpadb` database file stored in H2's `-baseDir`.

![H2 Web Console login page](imagens/GENERICH2.png)

4. Click **Connect**. A successful login loads the H2 Web Console, confirming that the H2 TCP server is reachable from outside the VM and that the database file was correctly initialised by the application.

![H2 Web Console connected, showing EMPLOYEE table](imagens/h2CONSOLE.png)

The console confirms end-to-end connectivity between the web application and the database. The `EMPLOYEE` table is visible in the schema tree on the left, having been created automatically by the Spring Boot application on first startup. Running `SELECT * FROM EMPLOYEE` returns the seeded record — `Frodo Baggins, ring bearer` — proving that the application successfully wrote data to the H2 database over the private network connection at `192.168.56.11:9092`. The version reported at the bottom of the tree (**H2 2.2.224**) matches the JAR downloaded by the `h2_database` role.

---

### 11.6 Successful Connection from the Web Application to H2

This step verifies that the `app` node (Tomcat) can communicate with the `h2` node over the private network via the JDBC TCP interface on port `9092`.

#### Verifying via the REST API

The most direct way to confirm the application-to-database connection is to hit the application's REST endpoint from the host browser:

1. Navigate to `http://localhost:8080/basic-0.0.1-SNAPSHOT/api/employees`.
2. The application queries the H2 database over `192.168.56.11:9092` and returns the result as a JSON response.

![Spring Boot REST API returning employee data from H2](imagens/endpointworking.png)

The response confirms full end-to-end connectivity. The API returns a HAL-formatted JSON payload containing two employee records — `Frodo Baggins` (ring bearer), seeded automatically by the application on startup, and `John Smith`, inserted directly into the H2 database via the Web Console to demonstrate that the application reads live database state. Each record includes its self-referencing hypermedia links, confirming the Spring Data REST layer is functioning correctly. This proves that Tomcat on `192.168.56.12` is successfully reading from H2 on `192.168.56.11:9092`.

#### Cross-Verifying via the H2 Web Console

To independently confirm that both records exist in the database, connect to the H2 Web Console at `http://localhost:8082` using the credentials from section 11.5 and run:
```sql
SELECT * FROM EMPLOYEE;
```

![H2 Web Console showing both employee records](imagens/h2Working.png)

The query returns both records — `ID 1: Frodo Baggins` and `ID 2: John Smith` — completing in 1 ms. Critically, `John Smith` was inserted directly into the database via the H2 Web Console, and the REST API immediately returned it without any application restart. This demonstrates that the application holds no local cache and that every request is a live query against the H2 instance running on `192.168.56.11`.

| Verification Point | Evidence |
|--------------------|----------|
| Tomcat is running and serving the application | REST endpoint responds at `localhost:8080` |
| Spring Boot connected to H2 on startup | `EMPLOYEE` table was created and seeded automatically |
| Application reads live database state | Record inserted directly via H2 Console appears instantly in the API |
| H2 TCP server accepts remote connections | Console connected via `jdbc:h2:tcp://192.168.56.11:9092` |
| Port forwarding is correctly configured | Both `localhost:8080` and `localhost:8082` accessible from host |

### 11.7 Idempotent Execution — Running Playbooks Twice

Idempotency means that running the playbook a second time produces the same result as the first, without errors and without making unnecessary changes. This is a fundamental requirement of well-written Ansible automation.

**Steps:**

Run the main playbook a second time without making any changes to the environment:
```bash
ansible-playbook playbookMAIN.yaml
```

**Stage 1 — Control node (`192.168.56.10`) second run:**

![build_app second run](imagens/build_app_2.png)

Compared to the first run, the behaviour is markedly different. Package installation returns `ok` (already installed), the `Clone Gradle project` task is **skipped** (the `stat` check found the directory already present), the `Build WAR file` task is also **skipped** (the WAR already exists), and the remaining tasks return `ok` with no changes made. No build work is repeated.

**Stage 2 — H2 database node (`192.168.56.11`) second run:**

![h2_database second run](imagens/h2_2.png)

Every task returns `ok` — packages are already installed, the `/opt/h2` directory already exists, the JAR is already downloaded, the systemd service file is identical, and the H2 service is already running and enabled. `changed=0` across the entire play.

**Stage 3 — App node (`192.168.56.12`) second run:**

![deploy_app second run](imagens/app_2.png)

Every task returns `ok` — packages are already installed, Tomcat is already running, the WAR file in `webapps/` is identical to the source, and port `8080` is already open. Crucially, the `Restart Tomcat` handler does **not** fire, because the WAR deploy task detected no change and issued no `notify`.

**Final PLAY RECAP — second run:**

![play recap second run](imagens/result_2.png)

| Host | ok | changed | skipped | failed |
|------|----|---------|---------|--------|
| `192.168.56.10` (ansible) | 7 | 0 | 2 | 0 |
| `192.168.56.11` (h2) | 7 | 0 | 0 | 0 |
| `192.168.56.12` (app) | 5 | 0 | 0 | 0 |

`changed=0` and `failed=0` across all three hosts confirms fully idempotent execution. The two `skipped` tasks on the `ansible` node correspond to `Clone Gradle project` and `Build WAR file`, both correctly bypassed by their `stat` guards. Every role produced the expected result without performing any redundant or destructive work.

Each role achieves idempotency through the following mechanisms:

| Task | Idempotency Mechanism |
|------|-----------------------|
| `apt` package installs | `state: present` — skips already-installed packages |
| Clone repository | `stat` check — task skipped if directory already exists |
| Build WAR file | `stat` check — task skipped if WAR already exists |
| Download H2 JAR | `get_url` — skipped if file is already present and unchanged |
| Create systemd service file | `copy` — skipped if file content is identical |
| Enable and start services | `systemd` — no action if service is already in the desired state |
| Deploy WAR to Tomcat | `copy` — skipped if file unchanged; `Restart Tomcat` handler only fires on change |

