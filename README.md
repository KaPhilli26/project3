# Kanyon Phillips CS 454 Project 3 — Reproducible Infrastructure with Terraform

## Prerequisites & Tools Used
- **Host Machine:** Windows 11 (Windows PowerShell)
- **Containerization:** Docker Desktop (Linux Engine), Docker `29.8.0` (build `88096ef`)
- **Infrastructure as Code:** Terraform `v1.17.2` (`windows_amd64`)
- **Provider:** `registry.terraform.io/kreuzwerker/docker` `v4.6.0` (pinned in `versions.tf` and `.terraform.lock.hcl`)
- **Testing:** Windows `curl.exe`
- **Help** Used project starter code, excercises 3 and 6, the lectures, the terraform CLI documentation https://developer.hashicorp.com/terraform/cli, the Docker with terraform documantion https://registry.terraform.io/providers/kreuzwerker/docker/latest/docs, https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.utility/tee-object?view=powershell-7.6 to generate `evidence\` automatically while testing using tee, https://asciiflow.com/#/ to create the diagram, and https://www.markdownguide.org/basic-syntax to create a nicer looking readme.md

---

## Build and Destroy

Run all commands from the project root directory in PowerShell. All commands are recorded at the top of each file in `evidence\`.

### Build and Provision
Build the application image (`app\app.js`, `app\Dockerfile`) with an explicit tag, initialize Terraform, and apply the configuration:

```powershell
docker build -t cs454-project3-api:1.0 .\app
terraform init
terraform apply
```

To override defaults (such as `host_port`), copy `terraform.tfvars.example` to `terraform.tfvars` and edit it before running `terraform apply`:

```powershell
Copy-Item terraform.tfvars.example terraform.tfvars
```

### Destroy
Remove all Terraform-managed resources using the same variable configuration:

```powershell
terraform destroy
```

---

## Architecture

```text
Host (localhost:<host_port>)                                   
  │                                                            
  │ TCP :<host_port> ─► container :3000                        
  ▼                                                            
┌───────────────────────────────────┐                          
│ API Container                     │                          
│ name: cs454-p3-<env>-api          │                          
│ image: cs454-project3-api:1.0     │                          
│ REDIS_HOST=cs454-p3-<env>-redis   │                          
└─────────────────┬─────────────────┘                          
                  │                                            
                  │ Private Docker Network (cs454-p3-<env>-net)
                  │ Internal DNS -> cs454-p3-<env>-redis:6379  
                  ▼                                            
┌───────────────────────────────────┐                          
│ Redis Container                   │                          
│ name: cs454-p3-<env>-redis        │                          
│ image: redis:7-alpine             │                          
│ (NO host port published)          │                          
└───────────────────────────────────┘                          
                  │                                            
                  │ Mounted at /data                           
                  ▼                                            
┌───────────────────────────────────┐                          
│ Named Docker Volume               │                          
│ name: cs454-p3-<env>-redis-data   │                          
└───────────────────────────────────┘                          
```

Only the API container publishes a host port (`var.host_port` -> `3000`). Redis is attached only to the private Docker network and does not publish port `6379` to the host.

---

## Design Decisions & Engineering Explanations

### Startup Ordering and Retry Behavior
Terraform's `depends_on = [docker_container.redis]` and the `REDIS_HOST` reference ensure Docker creates and starts the Redis container before the API container, but do not wait for a Redis healthcheck. Because `app\app.js` opens a new TCP connection to Redis per HTTP request with a 1500ms timeout and returns `redisError` in JSON instead of exiting, the API remains running and succeeds once Redis accepts connections.

### Controlled Variable Change (Part B)
Changing `host_port` from `8080` to `8081` in `terraform.tfvars` resulted in `1 to add, 0 to change, 1 to destroy` (`evidence/06-change-plan.txt`):
- **Replaced (`-/+`):** `docker_container.api` (`c1d98d9bf963` -> `96438aa6b950`). Docker container port bindings (`ports.external`) are immutable after creation, forcing replacement.
- **Unchanged:** `docker_network.app`, `docker_volume.redis_data`, `docker_image.api`, `docker_image.redis`, and `docker_container.redis` remained intact. `redisCount` continued from `3` to `4` (`evidence/08-http-test-after-change.txt`).
- **Updated Output:** `api_url` updated from `http://localhost:8080` to `http://localhost:8081`.

### State, Persistence, and Lifecycle (Part C)

**Managed Resources (`evidence/09-state-list.txt`):**
1. `docker_container.api` (`cs454-p3-dev-api`)
2. `docker_container.redis` (`cs454-p3-dev-redis`)
3. `docker_image.api` (`cs454-project3-api:1.0`)
4. `docker_image.redis` (`redis:7-alpine`)
5. `docker_network.app` (`cs454-p3-dev-net`)
6. `docker_volume.redis_data` (`cs454-p3-dev-redis-data`)

**API Container Replacement Test (`evidence/10-persistence-test.txt`):**
- **Before replacement:** `hostname = "96438aa6b950"`, `localCount = 2`, `redisCount = 5`, `redisError = null`.
- **After `terraform apply -replace="docker_container.api"`:** `hostname = "ffd016353db0"`, `localCount = 1`, `redisCount = 6`, `redisError = null`.
- In-memory `localCount` reset and the container ID changed, while `redisCount` persisted in Redis.

**Additional Test for Redis Durability:**
Replacing only the API container confirms state is stored outside the API process, not that Redis persists data across its own replacement. Proving Redis durability requires:
1. Ensuring Redis flushes data to `/data` (clean `SIGTERM` RDB snapshot, explicit `SAVE`, or AOF enabled via `command = ["redis-server", "--appendonly", "yes"]`).
2. Running `terraform apply -replace="docker_container.redis"` while keeping `docker_volume.redis_data` intact.
3. Sending an HTTP request to verify `redisCount` resumes from the prior value rather than resetting to `1`.

**Configuration vs. State and Manual Drift:**
- **Configuration (`.tf` files):** Declares the desired infrastructure.
- **State (`terraform.tfstate`):** Maps Terraform resource addresses to actual Docker resource IDs and attributes.
- **Manual Drift:** Modifying or removing a resource outside Terraform (e.g., `docker stop` or `docker rm`) causes drift. The next `terraform plan` or `terraform apply` refreshes live state from Docker, detects the mismatch, and plans actions to restore the `.tf` configuration.

**Teardown and Volume Cleanup:**
`terraform destroy` removes all six managed resources, including `docker_volume.redis_data` and its stored Redis data. In production, persistent volumes are separated or guarded with `lifecycle { prevent_destroy = true }`. Because `docker_image.api` sets `keep_locally = true`, `cs454-project3-api:1.0` remains cached locally after destroy.

### Terraform vs. Docker Compose (Part D)

| Area | Terraform (Docker Provider) | Docker Compose |
| :--- | :--- | :--- |
| **Scope** | Multi-provider IaC (cloud, Kubernetes, DNS, local Docker) | Single-host multi-container orchestration |
| **State** | Explicit `terraform.tfstate` file tracking resource IDs and drift | Implicit state inferred from Docker labels |
| **Changes** | `terraform plan` previews updates (`~`) vs. replacements (`-/+`) before `apply` | `docker compose up` applies changes directly |
| **Startup Ordering** | Resource-level `depends_on` (no container healthcheck wait) | Supports `depends_on` with `condition: service_healthy` |
| **Teardown** | `terraform destroy` deletes all managed resources, including volumes | `docker compose down` keeps named volumes unless `-v` is passed |

### Cloud Concept Mappings (Part D)

| Local Resource | Cloud Concept | AWS Equivalent | Azure Equivalent |
| :--- | :--- | :--- | :--- |
| `docker_container.api`, `docker_container.redis` | Container Workload | Amazon ECS (Fargate) or EKS | Azure Container Apps or AKS |

---

## Evidence (`evidence/`)

| File | Description |
| :--- | :--- |
| `01-validate.txt` | `terraform validate` output |
| `02-plan.txt` | Initial `terraform plan` (6 to add) |
| `03-apply.txt` | Initial `terraform apply` and outputs |
| `04-outputs.txt` | `terraform output` (`http://localhost:8080`) |
| `05-http-test-initial.txt` | Three `curl.exe` requests (`redisCount` `1` -> `3`) and `docker ps` |
| `06-change-plan.txt` | Part B `terraform plan` for `host_port = 8081` |
| `07-change-apply.txt` | Part B `terraform apply` and updated `api_url` |
| `08-http-test-after-change.txt` | `curl.exe` test on `http://localhost:8081` (`redisCount: 4`) |
| `09-state-list.txt` | `terraform state list` (6 resources) |
| `10-persistence-test.txt` | Before/after `curl.exe` output across API replacement (`redisCount` `5` -> `6`) |
| `11-api-replace.txt` | `terraform apply -replace="docker_container.api"` log |
| `12-destroy.txt` | `terraform destroy` output |
| `13-verify-cleanup.txt` | Post-destroy `docker ps`, `docker network ls`, and `docker volume ls` |

