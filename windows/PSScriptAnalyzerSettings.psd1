@{
    Severity = @('Error', 'Warning')
    ExcludeRules = @(
        # Interactive CLI installer and management commands intentionally use Write-Host
        # for user-facing banners while keeping Write-Output clean for data/JSON.
        'PSAvoidUsingWriteHost',
        # Internal library helpers do not expose interactive -WhatIf/-Confirm prompts.
        'PSUseShouldProcessForStateChangingFunctions'
    )
}
