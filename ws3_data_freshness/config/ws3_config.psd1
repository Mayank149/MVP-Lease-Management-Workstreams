@{
    DefaultConnection = "workplace_dev"
    SampleDataDir     = "sample_data\extracted"
    CoreSqlFiles      = @(
        "00_ws3_prereq_grants_by_admin.sql",
        "01_raw_stages_and_file_formats.sql",
        "02_raw_tables.sql",
        "03_load_raw_sample_data.sql",
        "04_lease_pdf_ai_parse.sql",
        "05_curated_dynamic_tables.sql",
        "06_streams_and_tasks_history.sql",
        "07_dmf_and_freshness_monitoring.sql",
        "08_reference_integration_hooks.sql"
    )
    VerifySqlFile     = "90_test_and_verify_ws3.sql"
}
