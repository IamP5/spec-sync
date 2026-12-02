# SpecSync

SpecSync is an AI research assistant for automotive market analysis. It turns manufacturer web pages and PDFs into a reviewed vehicle specification catalog, lets you compare configurations across manufacturers, and links every accepted value back to the source lines that support it.

![Research evidence panel: each extracted value shows the source term, the cited line range and the exact excerpt, plus the claims dropped because their cited lines did not contain the value](apps/pitch/public/captures/05-evidence.png)

_The evidence panel in the Portuguese (pt-BR) interface. Two proposed claims were dropped because the cited lines did not contain their values._

## What it is

Vehicle specifications are spread across manufacturer pages and brochures, use different names for the same attribute, and often omit values. A language model can read those documents, but its answers are hard to trust without proof. SpecSync has an agent extract claims with cited line ranges, cuts the evidence from the stored source text, and keeps a claim only if a human review accepts it. Users ask questions and compare vehicle configurations in a chat interface. Catalog answers come from reviewed data and show "not reported" or "conflicting" when the sources do not give one clear value.

## Technical highlights

- **Evidence comes from the source text, not from the model.** The ingestion pipeline numbers each line of the captured document. The model cites line ranges, and `excerptOf` in [`apps/ai/src/mastra/ingestion/evidence.ts`](apps/ai/src/mastra/ingestion/evidence.ts) cuts the excerpt from the stored text. A claim whose cited lines do not contain its value is dropped and reported to the reviewer.
- **The database enforces the knowledge model.** A deferred constraint trigger in [`V1__vehicle_knowledge.sql`](apps/api/src/main/resources/db/migration/V1__vehicle_knowledge.sql) rejects a `KNOWN` accepted specification without a non-rejected, evidenced assertion, and a `CONFLICTING` one with fewer than two. `NOT_REPORTED` is a separate status, so a missing value is never read as missing equipment. Flyway manages 19 migrations.
- **Ingestion is a bounded Mastra workflow.** [`workflow.ts`](apps/ai/src/mastra/ingestion/workflow.ts) captures the source, identifies the configurations it describes, extracts and verifies the claims of each configuration in parallel with one repair pass, and assembles a draft. The Spring Boot API stores the draft, owns review and publication, and runs the durable ingestion queue. A projection loads the reviewed catalog into Neo4j for graph retrieval.
- **Agent tools have explicit UI contracts.** [ADR-0001](docs/adr/0001-agentic-ui-contracts.md) requires typed tool results with explicit empty, partial and failed states. One tool result renders one component, streamed over AG-UI and dispatched by CopilotKit. The browser validates and renders results. It does not merge or rewrite tool calls to guess what the agent meant.
- **Module boundaries are tested, not only documented.** ArchUnit enforces the four clean-architecture rings in the API. Sheriff and tsarch enforce the domain and layer rules in the Angular and Expo apps. Husky and the agent Stop hooks run the fast checks of each changed project. CI runs `nx affected` for lint, architecture tests, build, test and Terraform validation, and a Terraform plan on pull requests that change `infra`.
- **Only the web app and the gateway are public.** The Hono gateway verifies Identity Platform ID tokens with Firebase Admin and calls the private API and AI services on Cloud Run with IAM identity tokens. GitHub Actions deploys through Workload Identity Federation, without service account keys. Terraform defines every resource.

## Architecture

```mermaid
flowchart LR
    user(["Browser or Expo app"])
    web["web<br/>Angular 22 SPA on nginx"]
    gateway["gateway<br/>Hono, verifies ID tokens"]
    api["api<br/>Spring Boot 4, Java 25"]
    ai["ai<br/>Mastra agent and ingestion workflow"]
    sql[("Cloud SQL<br/>PostgreSQL")]
    neo4j[("Neo4j AuraDB<br/>vehicle graph")]
    llm["OpenRouter models<br/>Vertex AI grounding"]
    idp["Identity Platform"]

    user --> web
    user -- "Bearer ID token" --> gateway
    gateway -- "verify token" --> idp
    gateway -- "/api" --> api
    gateway -- "/ai (AG-UI stream)" --> ai
    api --> sql
    api -- "ingestion jobs" --> ai
    ai -- "catalog reads" --> api
    ai -- "chat memory" --> sql
    ai --> neo4j
    ai --> llm
```

The `api` and `ai` services use internal ingress and accept only Cloud Run IAM calls. [`infra/README.md`](infra/README.md) has the full topology and [`apps/gateway/README.md`](apps/gateway/README.md) has the authentication flow.

## Tech stack

| Area           | Technology                                                                                    |
| -------------- | --------------------------------------------------------------------------------------------- |
| Web            | Angular 22, NgRx Signal Store, Tailwind CSS, Zard/shadcn components in `libs/ui`, CopilotKit  |
| Mobile         | Expo SDK 56, React Native, Expo Router, React Native Reusables, TanStack Query                |
| API            | Spring Boot 4, Java 25, Gradle, Flyway, ArchUnit, Spotless                                    |
| AI             | Mastra, AG-UI, CopilotKit runtime, OpenRouter, Gemini on Vertex AI for search grounding       |
| Gateway        | Hono on Node.js, Firebase Admin                                                               |
| Data           | PostgreSQL 18, Neo4j 5                                                                        |
| Infrastructure | Terraform, Google Cloud Run, Cloud SQL, Pub/Sub, Cloud Storage, Neo4j AuraDB, Cloudflare      |
| Tooling        | Nx 23, TypeScript 6, Vitest, Jest, ESLint, Sheriff, tsarch, Husky, commitlint, GitHub Actions |
| Pitch video    | Remotion                                                                                      |

## Run locally

You need Node.js 24 (see [`.nvmrc`](.nvmrc)), Docker, and Java 25 for the API. The chat, ingestion and sign-in flows also need a Google Cloud project with Identity Platform and Vertex AI, plus an OpenRouter API key.

1. Install the dependencies.

   ```sh
   npm ci
   ```

2. Start PostgreSQL and Neo4j, then serve the web app on `http://localhost:4200`. The `predev` script runs `docker compose up -d --wait postgres neo4j`.

   ```sh
   npm run dev
   ```

3. Apply the migrations, seed the catalog, and project it into Neo4j.

   ```sh
   npm exec -- nx run ai:data-migrate
   npm exec -- nx run ai:data-seed
   npm exec -- nx run ai:data-project
   ```

4. Start the API.

   ```sh
   npm exec -- nx run api:bootRun
   ```

5. Copy `apps/ai/.env.example` to `apps/ai/.env` and fill it in. Then start the AI service and Mastra Studio on `http://localhost:4111`.

   ```sh
   gcloud auth application-default login
   npm exec -- nx dev ai
   ```

6. Copy `apps/gateway/.env.example` to `apps/gateway/.env` and `apps/web/public/app-config.example.json` to `apps/web/public/app-config.json`. Then start the gateway.

   ```sh
   npm exec -- nx serve gateway
   ```

Run every project's lint, architecture tests, unit tests and builds with `npm run verify`. Each app's `AGENTS.md` lists its own checks.

## Repository layout

```text
apps/
  web/       Angular web app
  mobile/    Expo app for iOS and Android
  api/       Spring Boot API: catalog, review, ingestion queue, AI credits
  ai/        Mastra service: chat agent, tools, ingestion workflow, Neo4j retrieval
  gateway/   Hono gateway: authentication and routing to the private services
  pitch/     Remotion product video
libs/ui/     Shared design system for the web app
infra/       Terraform for Google Cloud, Cloudflare and Neo4j AuraDB
docs/        Workspace ADR, design notes and research
scripts/     Check runner for hooks, CI and npm run verify
tools/       Deploy and catalog scripts
```

## Documentation

- [`CONTEXT.md`](CONTEXT.md) defines the domain language: vehicle configuration, specification assertion, accepted specification, evidence and feature package.
- [ADR-0001: Explicit agentic UI contracts](docs/adr/0001-agentic-ui-contracts.md)
- [API ADRs](apps/api/docs/adr/): clean architecture with ArchUnit, use case and port conventions, error handling.
- [Web ADRs](apps/web/docs/adr/): Sheriff domains and layers, Signal Store state, runtime translation.
- [Mobile ADRs](apps/mobile/docs/adr/): Expo Router layers, design system, chat runtime.
- [OpenRouter model routing](docs/openrouter-model-routing.md) and [AI credits](docs/ai-credits-implementation.md)
- [Infrastructure](infra/README.md) and [gateway](apps/gateway/README.md) guides
