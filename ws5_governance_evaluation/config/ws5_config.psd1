@{
    DefaultConnection = "workplace_dev"
    CoreSqlFiles      = @(
        "00_ws5_prereq_checks_and_grants.sql",
        "01_entitlement_tables_and_matrix.sql",
        "02_classification_tags_and_masking.sql",
        "03_row_access_policies.sql",
        "04_audit_logging_and_feedback.sql",
        "05_evaluation_suite_and_cases.sql",
        "06_evaluation_and_security_runner.sql",
        "07_persona_domain_separation.sql"
    )
    VerifySqlFile     = "90_test_and_verify_ws5.sql"
}
