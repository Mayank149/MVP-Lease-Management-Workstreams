@{
    DefaultConnection = "workplace_dev"
    CoreSqlFiles      = @(
        "00_ws4_prereq_grants_by_admin.sql",
        "01_cortex_search_lease_chunks.sql",
        "02_custom_tools_freshness_and_search.sql",
        "03_threads_traces_and_feedback.sql",
        "04_cortex_agent_baseline.sql",
        "05_attach_ws2_semantic_views.sql",
        "06_register_snowflake_intelligence.sql",
        "07_ws5_governance_hooks.sql",
        "08_memory_retention.sql"
    )
    VerifySqlFile     = "90_test_and_verify_ws4.sql"
}
