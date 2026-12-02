# AuraDB is not managed in dev for now: instance 6b4eeb6d no longer exists in Aura
# project 5fb8597f-1eec-4da7-b44e-88fc721d8736 (checked 2026-12-02), so there is nothing
# to adopt. The AI service still receives the NEO4J_* secrets below; graph features stay
# unavailable until a new instance is created and those secrets get new versions.
# Restore the `neo4j_aura` module (modules/neo4j-aura) and its output to manage one again.

# Read metadata only: secret payloads stay outside Terraform state and plans.
data "google_secret_manager_secret" "neo4j" {
  for_each = toset(["NEO4J_URI", "NEO4J_USERNAME", "NEO4J_PASSWORD"])

  project   = var.project_id
  secret_id = each.value
}

resource "google_secret_manager_secret_iam_member" "ai_neo4j" {
  for_each = data.google_secret_manager_secret.neo4j

  secret_id = each.value.id
  role      = "roles/secretmanager.secretAccessor"
  member    = google_service_account.ai.member
}
