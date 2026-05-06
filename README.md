# My Awesome Project - Microservices System

> *A multi-agent microservices platform with intelligent AI-powered alerting, centralized management, and full observability stack.*
>
> *Hệ thống microservices đa agent với cảnh báo thông minh tích hợp AI, quản lý tập trung và stack giám sát toàn diện.*

---

## Architecture Overview / Kiến trúc tổng quan

```
┌─────────────────────────────────────────────────────────────┐
│                      MANAGER LAYER                          │
│  ┌─────────────┐  ┌──────────────┐  ┌───────────────────┐  │
│  │ API Gateway  │  │ Alert Service │  │ Analytics Service │  │
│  └─────────────┘  └──────────────┘  └───────────────────┘  │
│  ┌─────────────┐  ┌──────────────┐  ┌───────────────────┐  │
│  │Master Data   │  │Data Agg. Svc │  │ Automation Action │  │
│  └─────────────┘  └──────────────┘  └───────────────────┘  │
│  ┌─────────────┐                                            │
│  │Report Service│                                           │
│  └─────────────┘                                            │
├─────────────────────────────────────────────────────────────┤
│                     AGENT LAYER                              │
│  ┌──────────┐  ┌──────────┐  ┌──────────┐  ┌──────────┐   │
│  │Inventory  │  │  Order   │  │ Product  │  │ Revenue  │   │
│  │ Service   │  │ Service  │  │ Service  │  │ Service  │   │
│  └──────────┘  └──────────┘  └──────────┘  └──────────┘   │
│              Agent 1                    Agent 2              │
├─────────────────────────────────────────────────────────────┤
│                   MONITORING STACK                           │
│  ┌──────────┐  ┌──────────┐  ┌──────────┐  ┌──────────┐   │
│  │Prometheus│  │OpenSearch│  │ Grafana  │  │Fluent-bit│   │
│  └──────────┘  └──────────┘  └──────────┘  └──────────┘   │
└─────────────────────────────────────────────────────────────┘
```

---

## Tech Stack / Công nghệ sử dụng

| Layer | Technology / Công nghệ |
|-------|------------------------|
| **Backend** | Java 17, Spring Boot 4.0.3, Spring Cloud |
| **Database** | PostgreSQL (each agent has its own DB / mỗi agent có DB riêng) |
| **Message Queue** | Kafka / RabbitMQ |
| **Monitoring** | Prometheus, Grafana, OpenSearch, Fluent-bit |
| **AI / LLM** | OpenAI API (GPT-4o-mini) — anomaly analysis & intelligent alerting / phân tích bất thường & cảnh báo thông minh |
| **Container** | Docker, Kubernetes (AWS EKS) |
| **Cloud** | AWS (EKS, ECR, EC2, ALB, IAM, EBS CSI) |
| **CI/CD** | PowerShell scripts, Maven Wrapper |

---

## Project Structure / Cấu trúc thư mục

```
mana2/
├── agent1/                     # Agent 1 — Microservices
│   ├── inventoryService/       #   Inventory management / Quản lý tồn kho
│   ├── orderService/           #   Order management / Quản lý đơn hàng
│   ├── productService/         #   Product management / Quản lý sản phẩm
│   └── revenueService/         #   Revenue management / Quản lý doanh thu
├── agent2/                     # Agent 2 — Microservices (same structure / cấu trúc tương tự)
│   ├── inventoryService/
│   ├── orderService/
│   ├── productService/
│   └── revenueService/
├── manager/                    # Central management layer / Tầng quản lý trung tâm
│   ├── alertService/           #   AI-powered alerting + LLM analysis / Cảnh báo AI + phân tích LLM
│   ├── automationActionService/#   Automated actions / Hành động tự động
│   ├── centralAPIGateway/      #   Central API Gateway / API Gateway trung tâm
│   ├── centralAnalyticsService/#   Centralized analytics / Phân tích dữ liệu tập trung
│   ├── dataAggregationService/ #   Data aggregation from agents / Tổng hợp dữ liệu từ các agent
│   ├── masterDataService/      #   Master data / Dữ liệu chủ
│   └── reportService/          #   Reporting / Báo cáo
├── k8s/                        # Kubernetes manifests
│   ├── agent1/                 #   Manifests for Agent 1
│   ├── agent2/                 #   Manifests for Agent 2
│   ├── manager/                #   Manifests for Manager
│   ├── monitoring/             #   Monitoring stack (Prometheus, Grafana, OpenSearch, Fluent-bit)
│   ├── aws/                    #   AWS resources (IAM, ALB)
│   ├── namespaces/             #   Namespace definitions
│   ├── scripts/                #   Deployment scripts / Scripts triển khai
│   └── vibe-prompts/           #   Prompt templates for AI agent
├── docs/                       # Documentation / Tài liệu
│   ├── DB_MAPPING.md           #   Database mapping diagram / Sơ đồ mapping database
│   ├── DEPLOY_COMMANDS.md      #   Deployment commands / Lệnh deploy
│   ├── DEPLOYMENT_VALIDATION_CHECKLIST.md
│   ├── ROLLBACK_PLAYBOOK.md    #   Rollback procedures / Quy trình rollback
│   └── SRE_RUNBOOK.md          #   Operations runbook / Runbook vận hành
└── compile-all.ps1             # Build-all script / Script build toàn bộ hệ thống
```

---

## Key Features / Tính năng nổi bật

### 🤖 Alert Service — AI-Powered Intelligent Alerting / Cảnh báo thông minh với AI

| Feature | Description / Mô tả |
|---------|---------------------|
| **Automatic Anomaly Detection** / Phát hiện bất thường tự động | Collects Prometheus metrics + OpenSearch logs / Thu thập metrics từ Prometheus + logs từ OpenSearch |
| **LLM Analysis** / Phân tích LLM | Sends anomaly data to OpenAI GPT-4o-mini for root-cause analysis / Gửi dữ liệu bất thường cho GPT-4o-mini phân tích nguyên nhân |
| **Early Alert** / Cảnh báo sớm | Sends immediate email upon anomaly detection / Gửi email ngay khi phát hiện bất thường |
| **Async Detailed Alert** / Cảnh báo chi tiết bất đồng bộ | LLM performs deep analysis and sends a detailed follow-up email / LLM phân tích sâu và gửi email chi tiết sau |
| **Smart Cooldown** / Cooldown thông minh | Prevents email spam; each scope has its own cooldown / Tránh spam email, mỗi scope có cooldown riêng |
| **Fallback Mechanism** / Cơ chế dự phòng | Automatically retries with Chat Completions API if Responses API fails / Tự động thử Chat Completions API nếu Responses API thất bại |

### 🏗️ Multi-Agent Architecture / Kiến trúc đa Agent

- Each agent runs 4 independent services: **Inventory**, **Order**, **Product**, **Revenue**
- Mỗi agent chạy 4 service độc lập: **Inventory**, **Order**, **Product**, **Revenue**
- Separate PostgreSQL database per agent / Database PostgreSQL riêng biệt cho từng agent
- Easily extensible — add new agents with minimal effort / Dễ dàng mở rộng thêm agent mới

### 📊 Monitoring Stack / Stack giám sát

| Component | Role / Vai trò |
|-----------|----------------|
| **Prometheus** | Collects metrics from all services via `/actuator/prometheus` / Thu thập metrics từ tất cả service |
| **Grafana** | Visual dashboards for metrics / Dashboard trực quan hóa metrics |
| **OpenSearch + Fluent-bit** | Centralized log collection & search pipeline / Pipeline thu thập và tìm kiếm log tập trung |
| **OpenSearch Dashboards** | Web UI for log exploration & analysis / Giao diện xem và phân tích log |

---

## Prerequisites / Yêu cầu hệ thống

- **Java 17**+
- **Docker Desktop** (to build images / để build image)
- **kubectl** (configured for EKS / đã cấu hình kết nối EKS)
- **AWS CLI** (with valid credentials / đã cấu hình credentials)
- **PowerShell 7**+ (to run deployment scripts / để chạy script deploy)

---

## Build & Deploy / Build & Triển khai

### Build all services / Build toàn bộ hệ thống

```powershell
.\compile-all.ps1
```

### Build a single service / Build riêng một service

```powershell
cd manager\alertService
.\mvnw.cmd clean package -DskipTests
```

### Deploy to AWS EKS / Deploy lên AWS EKS

```powershell
cd k8s\scripts
.\tao.ps1
```

The `tao.ps1` script automates / Script `tao.ps1` tự động:
1. Create/manage EKS cluster / Tạo & quản lý EKS cluster
2. Build Docker images / Build Docker images
3. Push to ECR / Push lên ECR
4. Apply Kubernetes manifests / Apply Kubernetes manifests
5. Configure monitoring stack / Cấu hình monitoring stack

### Port-forward for local access / Port-forward để truy cập local

```powershell
# OpenSearch Dashboards
kubectl port-forward -n monitoring svc/opensearch-dashboards 5601:5601

# Grafana
kubectl port-forward -n monitoring svc/grafana 3000:3000

# OpenSearch API
kubectl port-forward -n monitoring svc/opensearch 9200:9200
```

---

## Secrets Configuration / Cấu hình Secrets

Required secrets (templates available in `k8s/*/secret.yaml`) / Các secret cần thiết (template có sẵn trong `k8s/*/secret.yaml`):

| Namespace | Secret | Description / Mô tả |
|-----------|--------|----------------------|
| `agent1` | `db-credentials` | PostgreSQL connection for Agent 1 / Kết nối PostgreSQL Agent 1 |
| `agent1` | `agent1-db-secrets` | Detailed database URLs / URL database chi tiết |
| `agent2` | `db-credentials` | PostgreSQL connection for Agent 2 / Kết nối PostgreSQL Agent 2 |
| `agent2` | `agent2-db-secrets` | Detailed database URLs / URL database chi tiết |
| `manager` | `openai-api` | OpenAI API key, model name, base URL |
| `manager` | `smtp-config` | SMTP server for alert emails / SMTP server gửi email cảnh báo |

---

## Access After Deploy / Truy cập sau khi deploy

| Service | URL | Credentials |
|---------|-----|-------------|
| Grafana | `http://localhost:3000` | `admin` / `admin` |
| OpenSearch Dashboards | `http://localhost:5601` | — |
| OpenSearch API | `http://localhost:9200` | — |
| Alert Service | `http://localhost:8093` | — |

---

## Useful Commands / Các lệnh hữu ích

```powershell
# View all pods with IPs / Xem tất cả pods kèm IP
kubectl get pods -A -o wide

# View node IPs / Xem IP các node
kubectl get nodes -o wide

# View pod logs / Xem log của pod
kubectl logs -n manager deployment/alert-service --tail=200

# Check non-running pods / Kiểm tra pod chưa chạy
kubectl get pods -A --field-selector=status.phase!=Running
```

---

## Documentation / Tài liệu tham khảo

- [DEPLOY_COMMANDS.md](docs/DEPLOY_COMMANDS.md) — Detailed deploy guide / Hướng dẫn deploy chi tiết
- [SRE_RUNBOOK.md](docs/SRE_RUNBOOK.md) — Operations runbook / Runbook vận hành
- [ROLLBACK_PLAYBOOK.md](docs/ROLLBACK_PLAYBOOK.md) — Rollback procedures / Quy trình rollback
- [DB_MAPPING.md](docs/DB_MAPPING.md) — Database schema diagram / Sơ đồ database

---

## Author / Tác giả

**hanhatminh8916** — [GitHub](https://github.com/hanhatminh8916)

---

## License

This project is under active development. / Dự án đang trong quá trình phát triển.
