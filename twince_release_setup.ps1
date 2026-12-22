$ErrorActionPreference = 'Stop'
Set-PSDebug -Off

$repository = 'RoZZ-PlaY6/Twince'
$alias = 'twince-release'
$credentialPointer = [IntPtr]::Zero
$confirmationPointer = [IntPtr]::Zero
$password = $null
$confirmation = $null
$env:TWINCE_KEYSTORE_PASSWORD = $null

try {
    if (-not (Get-Command keytool -ErrorAction SilentlyContinue)) {
        throw 'keytool is missing. Install a JDK, for example: winget install EclipseAdoptium.Temurin.17.JDK. Open a new PowerShell window and retry.'
    }
    if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
        throw 'GitHub CLI is missing. Install it with: winget install GitHub.cli. Open a new PowerShell window and retry.'
    }
    $previousPreference = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    & gh auth status --hostname github.com *> $null
    $ErrorActionPreference = $previousPreference
    if ($LASTEXITCODE -ne 0) {
        throw 'GitHub CLI is not authenticated. Run: gh auth login --hostname github.com --web. Then retry.'
    }
    $ErrorActionPreference = 'Continue'
    $adminAccess = & gh api "repos/$repository" --jq '.permissions.admin' 2>$null
    $ErrorActionPreference = $previousPreference
    if ($LASTEXITCODE -ne 0 -or $adminAccess -ne 'true') {
        throw "Cannot confirm administrator access to $repository. Sign in with an account allowed to manage repository Actions secrets and variables."
    }
    $ErrorActionPreference = 'Continue'
    & gh api "repos/$repository/actions/secrets/public-key" --silent 2>$null
    $ErrorActionPreference = $previousPreference
    if ($LASTEXITCODE -ne 0) {
        throw "Cannot access the Actions secrets public key for $repository. Check repository permissions and GitHub CLI authentication."
    }
    $ErrorActionPreference = 'Continue'
    $existingSecrets = @(& gh secret list --repo $repository 2>$null)
    $ErrorActionPreference = $previousPreference
    if ($LASTEXITCODE -ne 0) {
        throw "Cannot inspect Actions secret names for $repository. No key was created."
    }

    Write-Host 'Choose a private folder outside any Git repository, such as a protected folder in your Windows user profile.'
    $enteredPath = (Read-Host 'Full path for the permanent keystore, including filename').Trim().Trim('"')
    if (-not [IO.Path]::IsPathRooted($enteredPath)) {
        throw 'Enter an absolute keystore path.'
    }
    $parentPath = Split-Path -Parent $enteredPath
    if (-not (Test-Path -LiteralPath $parentPath -PathType Container)) {
        throw 'The destination folder must already exist. Create a private folder outside the repository and retry.'
    }
    $parentPath = (Resolve-Path -LiteralPath $parentPath).Path
    $directory = Get-Item -LiteralPath $parentPath
    while ($null -ne $directory) {
        if (Test-Path -LiteralPath (Join-Path $directory.FullName '.git')) {
            throw 'The keystore must be outside a Git repository.'
        }
        $directory = $directory.Parent
    }
    $keystorePath = Join-Path $parentPath (Split-Path -Leaf $enteredPath)
    $keyExists = Test-Path -LiteralPath $keystorePath -PathType Leaf
    if ((Test-Path -LiteralPath $keystorePath) -and -not $keyExists) {
        throw 'The chosen path exists but is not a file.'
    }
    $remoteKeystoreExists = @($existingSecrets | Where-Object { $_ -match '^ANDROID_KEYSTORE_BASE64\s' }).Count -gt 0
    if (-not $keyExists -and $remoteKeystoreExists) {
        throw 'The repository already has ANDROID_KEYSTORE_BASE64. Refusing to create a different key; locate the existing keystore and retry.'
    }
    if ($keyExists) {
        Write-Host 'The keystore exists and will be reused; it will not be overwritten.'
        Write-Host 'Proceed only if this is the keystore intended for this repository.'
        if ((Read-Host 'Type REUSE to continue') -cne 'REUSE') { throw 'Cancelled.' }
    } else {
        Write-Host 'A new keystore will be created once. Choose a strong password and save it in your password manager.'
    }

    $securePassword = Read-Host 'Keystore and signing-key password (hidden)' -AsSecureString
    $credentialPointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($securePassword)
    $password = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($credentialPointer)
    if ($password.Length -lt 12) { throw 'Use a password of at least 12 characters.' }
    if ($password -cnotmatch '^[\x20-\x7E]+$') { throw 'Use printable ASCII characters for the password so Java and GitHub CLI interpret it consistently.' }
    if (-not $keyExists) {
        $secureConfirmation = Read-Host 'Confirm password (hidden)' -AsSecureString
        $confirmationPointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secureConfirmation)
        $confirmation = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($confirmationPointer)
        if ($password -cne $confirmation) { throw 'Passwords did not match; no keystore was created.' }
    }
    $env:TWINCE_KEYSTORE_PASSWORD = $password

    if (-not $keyExists) {
        $previousPreference = $ErrorActionPreference
        try {
            $ErrorActionPreference = 'Continue'
            & keytool -genkeypair -keystore $keystorePath -storetype PKCS12 -alias $alias -keyalg RSA -keysize 3072 -validity 10000 -dname 'CN=Twince Android Release' -storepass:env TWINCE_KEYSTORE_PASSWORD -keypass:env TWINCE_KEYSTORE_PASSWORD *> $null
            $keytoolExit = $LASTEXITCODE
        } finally { $ErrorActionPreference = $previousPreference }
        if ($keytoolExit -ne 0) {
            throw 'Keystore creation failed. Inspect the destination before retrying; the script will never overwrite an existing file.'
        }
    }
    $previousPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        $certificateDetails = & keytool -J-Duser.language=en -J-Duser.country=US -list -v -keystore $keystorePath -alias $alias -storepass:env TWINCE_KEYSTORE_PASSWORD 2>$null
        $keytoolExit = $LASTEXITCODE
    } finally { $ErrorActionPreference = $previousPreference }
    if ($keytoolExit -ne 0) { throw 'Could not open the keystore and its twince-release alias. Check the path and password.' }
    $fingerprintLine = @($certificateDetails | Where-Object { $_ -match 'SHA256:\s*([0-9A-Fa-f:]+)' })
    if ($fingerprintLine.Count -ne 1 -or $fingerprintLine[0] -notmatch 'SHA256:\s*([0-9A-Fa-f:]+)') {
        throw 'Could not read the signing certificate fingerprint. No GitHub settings were changed.'
    }
    $fingerprint = $Matches[1].Replace(':', '').ToUpperInvariant()
    if ($fingerprint -notmatch '^[0-9A-F]{64}$') { throw 'Invalid signing certificate fingerprint.' }

    Write-Host 'Proposed version base: 12. The local project configured build number 11; the installed APK and highest distributed code have not been verified.'
    Write-Host 'The release docs require a base above every previously distributed code. Check and use a higher value if needed.'
    $baseInput = Read-Host 'Version base [12]'
    if ([string]::IsNullOrWhiteSpace($baseInput)) { $baseInput = '12' }
    $versionBase = 0
    if (-not [int]::TryParse($baseInput, [ref]$versionBase) -or $versionBase -lt 12) {
        throw 'Enter an integer version base of at least 12.'
    }
    Write-Host 'Keep the keystore and its password in separate secure backups before distributing any APK.'
    Write-Host 'This will create or replace the five required Actions secrets and version variable in RoZZ-PlaY6/Twince.'
    if ((Read-Host 'Type CONFIGURE to continue') -cne 'CONFIGURE') { throw 'Cancelled; the local keystore was preserved.' }

    function Set-TwinceSecret([string]$name, [string]$value) {
        $ErrorActionPreference = 'Continue'
        $value | & gh secret set $name --repo $repository *> $null
        if ($LASTEXITCODE -ne 0) { throw "Could not set $name. Some earlier secrets may have been set; retry with the same keystore." }
        Write-Host "Configured $name"
    }

    Set-TwinceSecret 'ANDROID_KEYSTORE_PASSWORD' $password
    Set-TwinceSecret 'ANDROID_KEY_ALIAS' $alias
    Set-TwinceSecret 'ANDROID_KEY_PASSWORD' $password
    Set-TwinceSecret 'ANDROID_SIGNING_CERT_SHA256' $fingerprint
    $keystoreBase64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes($keystorePath))
    Set-TwinceSecret 'ANDROID_KEYSTORE_BASE64' $keystoreBase64
    $keystoreBase64 = $null
    $ErrorActionPreference = 'Continue'
    & gh variable set ANDROID_RELEASE_VERSION_BASE --repo $repository --body "$versionBase" *> $null
    $ErrorActionPreference = $previousPreference
    if ($LASTEXITCODE -ne 0) { throw 'Could not set ANDROID_RELEASE_VERSION_BASE. Secrets may already be set; retry with the same keystore.' }
    Write-Host "Configured ANDROID_RELEASE_VERSION_BASE to $versionBase."
    Write-Host "Keystore: $keystorePath"
    Write-Host 'Back up the keystore to a second protected location and save its password and alias in a password manager. Verify both backups can be recovered.'
    Write-Host 'Before distributing every APK, check its versionCode exceeds the previous distributed APK signed with this key.'
} catch {
    Write-Error $_
    exit 1
} finally {
    $env:TWINCE_KEYSTORE_PASSWORD = $null
    $password = $null
    $confirmation = $null
    $keystoreBase64 = $null
    if ($credentialPointer -ne [IntPtr]::Zero) { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($credentialPointer) }
    if ($confirmationPointer -ne [IntPtr]::Zero) { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($confirmationPointer) }
}
