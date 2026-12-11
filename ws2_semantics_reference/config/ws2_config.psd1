@{
    DefaultConnection = "workplace_dev"
    CoreSqlFiles      = @(
        "00_ws2_prereq_checks_and_grants.sql",
        "01_reference_canonical_tables.sql",
        "02_reference_seed_and_crosswalk_rules.sql",
        "03_semantic_base_views.sql",
        "04_semantic_view_utilisation.sql",
        "05_semantic_view_leasing.sql",
        "06_semantic_view_workplace.sql",
        "07_ws3_ws4_ws5_integration_hooks.sql"
    )
    VerifySqlFile     = "90_test_and_verify_ws2.sql"
}
