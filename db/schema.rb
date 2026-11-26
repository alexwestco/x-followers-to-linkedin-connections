# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_11_26_160100) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "linkedin_bridge_accounts", force: :cascade do |t|
    t.string "connection_status", default: "disconnected", null: false
    t.datetime "created_at", null: false
    t.integer "daily_limit", default: 5, null: false
    t.text "discovery_cursor"
    t.string "discovery_cursor_username"
    t.boolean "discovery_enabled", default: false, null: false
    t.string "end_time", default: "17:00", null: false
    t.jsonb "follower_snapshot_ids", default: [], null: false
    t.string "invite_rate", default: "automatic", null: false
    t.string "linkedin_name"
    t.string "linkedin_profile_url"
    t.datetime "next_dispatch_at"
    t.string "pair_code_digest"
    t.datetime "pair_code_expires_at"
    t.datetime "runner_last_seen_at"
    t.string "runner_token_digest"
    t.datetime "runner_token_expires_at"
    t.string "runner_transport"
    t.boolean "sending_enabled", default: false, null: false
    t.datetime "snapshot_completed_at"
    t.string "snapshot_username"
    t.string "start_time", default: "09:00", null: false
    t.string "timezone", default: "UTC", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.boolean "weekdays_only", default: true, null: false
    t.string "x_username"
    t.index ["pair_code_digest"], name: "index_linkedin_bridge_accounts_on_pair_code_digest", unique: true
    t.index ["runner_token_digest"], name: "index_linkedin_bridge_accounts_on_runner_token_digest", unique: true
    t.index ["user_id"], name: "index_linkedin_bridge_accounts_on_user_id", unique: true
  end

  create_table "linkedin_bridge_discovery_runs", force: :cascade do |t|
    t.integer "attempts", default: 0, null: false
    t.boolean "baseline", default: false, null: false
    t.jsonb "candidate_profiles", default: {}, null: false
    t.date "checked_on", null: false
    t.string "claim_token"
    t.datetime "claimed_at"
    t.datetime "completed_at"
    t.decimal "cost_usd", precision: 12, scale: 6, default: "0.0", null: false
    t.datetime "created_at", null: false
    t.string "error_code"
    t.integer "expected_followers"
    t.integer "followers_found", default: 0, null: false
    t.bigint "linkedin_bridge_account_id", null: false
    t.integer "matches_found", default: 0, null: false
    t.integer "pages_checked", default: 0, null: false
    t.integer "profiles_checked", default: 0, null: false
    t.boolean "snapshot_complete", default: false, null: false
    t.text "snapshot_cursor"
    t.jsonb "snapshot_ids", default: [], null: false
    t.string "status", default: "pending", null: false
    t.datetime "updated_at", null: false
    t.string "x_username", null: false
    t.index ["linkedin_bridge_account_id", "x_username", "checked_on"], name: "index_bridge_discovery_per_day", unique: true
    t.index ["linkedin_bridge_account_id"], name: "idx_on_linkedin_bridge_account_id_eb9089d819"
  end

  create_table "linkedin_bridge_events", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.jsonb "details", default: {}, null: false
    t.string "kind", null: false
    t.bigint "linkedin_bridge_account_id", null: false
    t.datetime "updated_at", null: false
    t.index ["linkedin_bridge_account_id", "kind", "created_at"], name: "index_bridge_events_by_account_and_kind"
    t.index ["linkedin_bridge_account_id"], name: "index_linkedin_bridge_events_on_linkedin_bridge_account_id"
  end

  create_table "linkedin_bridge_followers", force: :cascade do |t|
    t.datetime "checked_at"
    t.integer "confidence"
    t.datetime "created_at", null: false
    t.date "discovered_on", null: false
    t.jsonb "evidence", default: [], null: false
    t.bigint "linkedin_bridge_account_id", null: false
    t.bigint "linkedin_bridge_invitation_id"
    t.string "linkedin_image_url", limit: 2048
    t.string "linkedin_name"
    t.string "linkedin_url"
    t.datetime "matched_at"
    t.string "owner_x_username", null: false
    t.jsonb "profile", default: {}, null: false
    t.string "status", default: "pending", null: false
    t.datetime "updated_at", null: false
    t.string "x_username", null: false
    t.index ["linkedin_bridge_account_id", "owner_x_username", "x_username"], name: "index_bridge_followers_unique_identity", unique: true
    t.index ["linkedin_bridge_account_id"], name: "index_linkedin_bridge_followers_on_linkedin_bridge_account_id"
    t.index ["linkedin_bridge_invitation_id"], name: "idx_on_linkedin_bridge_invitation_id_0861b34948"
  end

  create_table "linkedin_bridge_invitations", force: :cascade do |t|
    t.string "claim_digest"
    t.integer "confidence"
    t.datetime "created_at", null: false
    t.date "discovered_on", null: false
    t.string "failure_code"
    t.datetime "lease_expires_at"
    t.bigint "linkedin_bridge_account_id", null: false
    t.string "linkedin_name"
    t.string "linkedin_url", null: false
    t.boolean "manually_scheduled", default: false, null: false
    t.datetime "scheduled_at"
    t.datetime "sent_at"
    t.datetime "started_at"
    t.string "status", default: "queued", null: false
    t.datetime "updated_at", null: false
    t.string "x_username"
    t.index ["linkedin_bridge_account_id", "linkedin_url"], name: "index_bridge_invites_unique_recipient", unique: true
    t.index ["linkedin_bridge_account_id"], name: "index_bridge_invitations_on_account"
    t.index ["status", "scheduled_at"], name: "index_bridge_invites_due"
  end

  create_table "solid_queue_batch_executions", force: :cascade do |t|
    t.bigint "batch_id", null: false
    t.datetime "created_at", null: false
    t.bigint "job_id", null: false
    t.index ["batch_id"], name: "index_solid_queue_batch_executions_on_batch_id"
    t.index ["job_id"], name: "index_solid_queue_batch_executions_on_job_id", unique: true
  end

  create_table "solid_queue_batches", force: :cascade do |t|
    t.string "active_job_batch_id"
    t.integer "completed_jobs", default: 0, null: false
    t.datetime "created_at", null: false
    t.string "description"
    t.datetime "enqueued_at"
    t.datetime "failed_at"
    t.integer "failed_jobs", default: 0, null: false
    t.datetime "finished_at"
    t.text "metadata"
    t.text "on_failure"
    t.text "on_finish"
    t.text "on_success"
    t.integer "total_jobs", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["active_job_batch_id"], name: "index_solid_queue_batches_on_active_job_batch_id", unique: true
    t.index ["finished_at"], name: "index_solid_queue_batches_on_finished_at"
  end

  create_table "solid_queue_blocked_executions", force: :cascade do |t|
    t.string "concurrency_key", null: false
    t.datetime "created_at", null: false
    t.datetime "expires_at", null: false
    t.bigint "job_id", null: false
    t.integer "priority", default: 0, null: false
    t.string "queue_name", null: false
    t.index ["concurrency_key", "priority", "job_id"], name: "index_solid_queue_blocked_executions_for_release"
    t.index ["expires_at", "concurrency_key"], name: "index_solid_queue_blocked_executions_for_maintenance"
    t.index ["job_id"], name: "index_solid_queue_blocked_executions_on_job_id", unique: true
  end

  create_table "solid_queue_claimed_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "job_id", null: false
    t.bigint "process_id"
    t.index ["job_id"], name: "index_solid_queue_claimed_executions_on_job_id", unique: true
    t.index ["process_id", "job_id"], name: "index_solid_queue_claimed_executions_on_process_id_and_job_id"
  end

  create_table "solid_queue_failed_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "error"
    t.bigint "job_id", null: false
    t.index ["job_id"], name: "index_solid_queue_failed_executions_on_job_id", unique: true
  end

  create_table "solid_queue_jobs", force: :cascade do |t|
    t.string "active_job_id"
    t.text "arguments"
    t.bigint "batch_id"
    t.string "class_name", null: false
    t.string "concurrency_key"
    t.datetime "created_at", null: false
    t.datetime "finished_at"
    t.integer "priority", default: 0, null: false
    t.string "queue_name", null: false
    t.datetime "scheduled_at"
    t.datetime "updated_at", null: false
    t.index ["active_job_id"], name: "index_solid_queue_jobs_on_active_job_id"
    t.index ["batch_id"], name: "index_solid_queue_jobs_on_batch_id"
    t.index ["class_name"], name: "index_solid_queue_jobs_on_class_name"
    t.index ["finished_at"], name: "index_solid_queue_jobs_on_finished_at"
    t.index ["queue_name", "finished_at"], name: "index_solid_queue_jobs_for_filtering"
    t.index ["scheduled_at", "finished_at"], name: "index_solid_queue_jobs_for_alerting"
  end

  create_table "solid_queue_pauses", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "queue_name", null: false
    t.index ["queue_name"], name: "index_solid_queue_pauses_on_queue_name", unique: true
  end

  create_table "solid_queue_processes", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "hostname"
    t.string "kind", null: false
    t.datetime "last_heartbeat_at", null: false
    t.text "metadata"
    t.string "name", null: false
    t.integer "pid", null: false
    t.bigint "supervisor_id"
    t.index ["last_heartbeat_at"], name: "index_solid_queue_processes_on_last_heartbeat_at"
    t.index ["name", "supervisor_id"], name: "index_solid_queue_processes_on_name_and_supervisor_id", unique: true
    t.index ["supervisor_id"], name: "index_solid_queue_processes_on_supervisor_id"
  end

  create_table "solid_queue_ready_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "job_id", null: false
    t.integer "priority", default: 0, null: false
    t.string "queue_name", null: false
    t.index ["job_id"], name: "index_solid_queue_ready_executions_on_job_id", unique: true
    t.index ["priority", "job_id"], name: "index_solid_queue_poll_all"
    t.index ["queue_name", "priority", "job_id"], name: "index_solid_queue_poll_by_queue"
  end

  create_table "solid_queue_recurring_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "job_id", null: false
    t.datetime "run_at", null: false
    t.string "task_key", null: false
    t.index ["job_id"], name: "index_solid_queue_recurring_executions_on_job_id", unique: true
    t.index ["task_key", "run_at"], name: "index_solid_queue_recurring_executions_on_task_key_and_run_at", unique: true
  end

  create_table "solid_queue_recurring_tasks", force: :cascade do |t|
    t.text "arguments"
    t.string "class_name"
    t.string "command", limit: 2048
    t.datetime "created_at", null: false
    t.text "description"
    t.string "key", null: false
    t.integer "priority", default: 0
    t.string "queue_name"
    t.string "schedule", null: false
    t.boolean "static", default: true, null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_solid_queue_recurring_tasks_on_key", unique: true
    t.index ["static"], name: "index_solid_queue_recurring_tasks_on_static"
  end

  create_table "solid_queue_scheduled_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "job_id", null: false
    t.integer "priority", default: 0, null: false
    t.string "queue_name", null: false
    t.datetime "scheduled_at", null: false
    t.index ["job_id"], name: "index_solid_queue_scheduled_executions_on_job_id", unique: true
    t.index ["scheduled_at", "priority", "job_id"], name: "index_solid_queue_dispatch_all"
  end

  create_table "solid_queue_semaphores", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "expires_at", null: false
    t.string "key", null: false
    t.datetime "updated_at", null: false
    t.integer "value", default: 1, null: false
    t.index ["expires_at"], name: "index_solid_queue_semaphores_on_expires_at"
    t.index ["key", "value"], name: "index_solid_queue_semaphores_on_key_and_value"
    t.index ["key"], name: "index_solid_queue_semaphores_on_key", unique: true
  end

  create_table "users", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "email_address", null: false
    t.datetime "updated_at", null: false
    t.index ["email_address"], name: "index_users_on_email_address", unique: true
  end

  add_foreign_key "linkedin_bridge_accounts", "users"
  add_foreign_key "linkedin_bridge_discovery_runs", "linkedin_bridge_accounts"
  add_foreign_key "linkedin_bridge_events", "linkedin_bridge_accounts"
  add_foreign_key "linkedin_bridge_followers", "linkedin_bridge_accounts"
  add_foreign_key "linkedin_bridge_followers", "linkedin_bridge_invitations"
  add_foreign_key "linkedin_bridge_invitations", "linkedin_bridge_accounts"
  add_foreign_key "solid_queue_batch_executions", "solid_queue_batches", column: "batch_id", on_delete: :cascade
  add_foreign_key "solid_queue_batch_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_blocked_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_claimed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_failed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_ready_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_recurring_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_scheduled_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
end
