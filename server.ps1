param(
    [int]$Port = 8765
)

$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Web.Extensions

$script:RootDir = if ($PSScriptRoot) { $PSScriptRoot } elseif ($MyInvocation.MyCommand.Path) { Split-Path -Parent $MyInvocation.MyCommand.Path } else { (Get-Location).Path }
$script:DbDir = Join-Path $script:RootDir "database"
$script:DbLock = New-Object System.Object

# ==============================================================================
# KONSTANTA PEMETAAN KOLOM (INDEX-BASED COLUMN MAPPING)
# ==============================================================================
$COL_KELAS = @{
    ID = 0; NAMA = 1; TINGKAT = 2; TAHUN_AJARAN = 3; WALI_KELAS = 4; KAPASITAS = 5; STATUS = 6
}
$HEADERS_KELAS = @("IDKelas", "NamaKelas", "Tingkat", "TahunAjaran", "WaliKelas", "Kapasitas", "Status")

$COL_SISWA = @{
    ID = 0; NISN = 1; NAMA = 2; JK = 3; ID_KELAS = 4; NAMA_KELAS = 5; BARCODE = 6;
    FOTO = 7; FACE = 8; STATUS = 9; NO_ORTU = 10; CREATED_AT = 11
}
$HEADERS_SISWA = @("IDSiswa", "NISN", "NamaLengkap", "JenisKelamin", "IDKelas", "NamaKelas", "KodeBarcode", "FotoProfil", "FaceDescriptor", "StatusSiswa", "NoHPOrtu", "TerdaftarPada")

$COL_GURU = @{
    ID = 0; NIP = 1; NAMA = 2; JK = 3; JABATAN = 4; KELAS_AMPUAN = 5; BARCODE = 6;
    FOTO = 7; FACE = 8; STATUS = 9; CREATED_AT = 10
}
$HEADERS_GURU = @("IDGuru", "NIP", "NamaLengkap", "JenisKelamin", "Jabatan", "KelasAmpuan", "KodeBarcode", "FotoProfil", "FaceDescriptor", "StatusGuru", "TerdaftarPada")

$COL_PRESENSI = @{
    ID = 0; TANGGAL = 1; KATEGORI = 2; ID_SUBJEK = 3; NOMOR_INDUK = 4; NAMA = 5;
    KELAS_JABATAN = 6; JAM_MASUK = 7; JAM_PULANG = 8; STATUS = 9; MENIT_TELAT = 10;
    METODE_MASUK = 11; METODE_PULANG = 12; BUKTI_FOTO = 13; KETERANGAN = 14; DICATAT_OLEH = 15
}
$HEADERS_PRESENSI = @("IDPresensi", "Tanggal", "Kategori", "IDSubjek", "NomorInduk", "NamaSubjek", "KelasJabatan", "JamMasuk", "JamPulang", "StatusKehadiran", "MenitTerlambat", "MetodeMasuk", "MetodePulang", "BuktiFotoMasuk", "Keterangan", "DicatatOleh")

$COL_MUTASI = @{
    ID = 0; TANGGAL = 1; JENIS = 2; ID_SISWA = 3; NAMA_SISWA = 4;
    KELAS_ASAL = 5; KELAS_TUJUAN = 6; KETERANGAN = 7; OPERATOR = 8
}
$HEADERS_MUTASI = @("IDMutasi", "Tanggal", "JenisMutasi", "IDSiswa", "NamaSiswa", "KelasAsal", "KelasTujuan", "Keterangan", "Operator")

$COL_LIBUR = @{
    ID = 0; TANGGAL = 1; KETERANGAN = 2; JENIS = 3
}
$HEADERS_LIBUR = @("IDLibur", "Tanggal", "Keterangan", "Jenis")

$COL_SETTING = @{
    KUNCI = 0; NILAI = 1
}
$HEADERS_SETTING = @("Kunci", "Nilai")

$COL_AKUN = @{
    ID = 0; USERNAME = 1; PASSWORD_HASH = 2; NAMA_TAMPIL = 3; PERAN = 4; KELAS_BINAAN = 5; STATUS = 6
}
$HEADERS_AKUN = @("IDAkun", "Username", "PasswordHash", "NamaTampil", "Peran", "KelasBinaan", "Status")

# ==============================================================================
# HELPER JSON, HASHING & FILE DATABASE
# ==============================================================================
$script:JsonEscaper = New-Object System.Web.Script.Serialization.JavaScriptSerializer
$script:JsonEscaper.MaxJsonLength = 52428800

function Write-JsonNode([System.Text.StringBuilder]$sb, $val) {
    if ($null -eq $val) {
        [void]$sb.Append("null")
        return
    }
    if ($val -is [bool]) {
        [void]$sb.Append($(if ($val) { "true" } else { "false" }))
        return
    }
    if ($val -is [int] -or $val -is [long] -or $val -is [double] -or $val -is [float] -or $val -is [decimal]) {
        [void]$sb.Append(([Convert]::ToString($val, [System.Globalization.CultureInfo]::InvariantCulture)))
        return
    }
    if ($val -is [string] -or $val -is [char]) {
        [void]$sb.Append($script:JsonEscaper.Serialize([string]$val))
        return
    }
    if ($val -is [System.Collections.IDictionary]) {
        [void]$sb.Append("{")
        $first = $true
        foreach ($k in $val.Keys) {
            if (-not $first) { [void]$sb.Append(",") }
            $first = $false
            [void]$sb.Append($script:JsonEscaper.Serialize([string]$k))
            [void]$sb.Append(":")
            Write-JsonNode $sb $val[$k]
        }
        [void]$sb.Append("}")
        return
    }
    if ($val -is [System.Collections.IEnumerable]) {
        [void]$sb.Append("[")
        $first = $true
        foreach ($item in $val) {
            if (-not $first) { [void]$sb.Append(",") }
            $first = $false
            Write-JsonNode $sb $item
        }
        [void]$sb.Append("]")
        return
    }
    [void]$sb.Append($script:JsonEscaper.Serialize([string]$val))
}

function ConvertTo-SafeJson($obj) {
    $sb = New-Object System.Text.StringBuilder
    Write-JsonNode $sb $obj
    return $sb.ToString()
}

function ConvertFrom-SafeJson([string]$json) {
    $js = New-Object System.Web.Script.Serialization.JavaScriptSerializer
    $js.MaxJsonLength = 52428800
    return $js.DeserializeObject($json)
}

function Get-Sha256Hash([string]$text) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($text)
    $hash = $sha.ComputeHash($bytes)
    return ([System.BitConverter]::ToString($hash) -replace "-", "").ToLowerInvariant()
}

function Get-TablePath([string]$tableName) {
    return Join-Path $script:DbDir ($tableName + ".json")
}

function Read-Table([string]$tableName, [string[]]$expectedHeaders) {
    $path = Get-TablePath $tableName
    if (-not (Test-Path $path)) {
        return @{ headers = $expectedHeaders; rows = (New-Object System.Collections.ArrayList) }
    }
    $raw = [System.IO.File]::ReadAllText($path, [System.Text.Encoding]::UTF8)
    $parsed = ConvertFrom-SafeJson $raw
    $headers = New-Object System.Collections.ArrayList
    if ($parsed["headers"]) {
        foreach ($h in $parsed["headers"]) { [void]$headers.Add([string]$h) }
    }
    # Safe Migration: tambahkan kolom baru di paling kanan jika ada
    foreach ($eh in $expectedHeaders) {
        if (-not $headers.Contains($eh)) {
            [void]$headers.Add($eh)
        }
    }
    $rows = New-Object System.Collections.ArrayList
    if ($parsed["rows"]) {
        foreach ($r in $parsed["rows"]) {
            $rowList = New-Object System.Collections.ArrayList
            foreach ($cell in $r) { [void]$rowList.Add($cell) }
            while ($rowList.Count -lt $headers.Count) { [void]$rowList.Add("") }
            [void]$rows.Add($rowList)
        }
    }
    return @{ headers = $headers; rows = $rows }
}

function Save-Table([string]$tableName, $tableObj) {
    $path = Get-TablePath $tableName
    $json = ConvertTo-SafeJson $tableObj
    [System.IO.File]::WriteAllText($path, $json, [System.Text.Encoding]::UTF8)
}

function New-SequentialId([string]$prefix, [string]$periodStr, $rows, [int]$idCol) {
    $fullPrefix = "$prefix-$periodStr-"
    $maxNum = 0
    foreach ($row in $rows) {
        $val = [string]$row[$idCol]
        if ($val.StartsWith($fullPrefix)) {
            $suffix = $val.Substring($fullPrefix.Length)
            $num = 0
            if ([int]::TryParse($suffix, [ref]$num)) {
                if ($num -gt $maxNum) { $maxNum = $num }
            }
        }
    }
    $next = $maxNum + 1
    return $fullPrefix + $next.ToString("D3")
}

function Make-Row([object[]]$values) {
    $list = New-Object System.Collections.ArrayList
    foreach ($v in $values) { [void]$list.Add($v) }
    Write-Output -NoEnumerate $list
}

function Get-SettingsMap($table) {
    $map = @{}
    foreach ($row in $table.rows) {
        $map[[string]$row[$COL_SETTING.KUNCI]] = [string]$row[$COL_SETTING.NILAI]
    }
    return $map
}

function Initialize-Database {
    if (-not (Test-Path $script:DbDir)) {
        New-Item -ItemType Directory -Path $script:DbDir | Out-Null
    }

    # 1. PengaturanSekolah
    $pSettings = Get-TablePath "PengaturanSekolah"
    if (-not (Test-Path $pSettings)) {
        $rows = New-Object System.Collections.ArrayList
        $defaults = @(
            @("NamaSekolah", "SMP Negeri 6 Bathin Solapan"),
            @("AlamatSekolah", "Jl. Lintas Duri - Dumai, Kec. Bathin Solapan, Kab. Bengkalis, Riau"),
            @("NamaKepsek", "Drs. H. Ahmad Syafii, M.Pd"),
            @("NIPKepsek", "196904121995121002"),
            @("TahunAjaran", "2026/2027"),
            @("Semester", "Ganjil"),
            @("JamMasukSiswa", "07:15"),
            @("ToleransiSiswaMenit", "10"),
            @("JamPulangSiswa", "13:30"),
            @("BatasMulaiPulang", "11:30"),
            @("JamMasukGuru", "07:00"),
            @("ToleransiGuruMenit", "15"),
            @("JamPulangGuru", "14:00"),
            @("HariAktif", "1,2,3,4,5,6"),
            @("PinKiosk", "123456"),
            @("AmbangKemiripanWajah", "0.48")
        )
        foreach ($d in $defaults) { [void]$rows.Add((Make-Row $d)) }
        Save-Table "PengaturanSekolah" @{ headers = $HEADERS_SETTING; rows = $rows }
    } else {
        $t = Read-Table "PengaturanSekolah" $HEADERS_SETTING
        Save-Table "PengaturanSekolah" $t
    }

    # 2. AkunPengguna
    $pAkun = Get-TablePath "AkunPengguna"
    if (-not (Test-Path $pAkun)) {
        $rows = New-Object System.Collections.ArrayList
        [void]$rows.Add((Make-Row @("USR-202607-001", "admin", (Get-Sha256Hash "admin123"), "Operator TU SMPN 6", "Admin", "Semua", "Aktif")))
        [void]$rows.Add((Make-Row @("USR-202607-002", "piket", (Get-Sha256Hash "piket123"), "Guru Piket Harian", "GuruPiket", "Semua", "Aktif")))
        [void]$rows.Add((Make-Row @("USR-202607-003", "walikelas7a", (Get-Sha256Hash "guru123"), "Siti Aminah, S.Pd (Wali 7A)", "GuruPiket", "7A", "Aktif")))
        Save-Table "AkunPengguna" @{ headers = $HEADERS_AKUN; rows = $rows }
    } else {
        $t = Read-Table "AkunPengguna" $HEADERS_AKUN
        Save-Table "AkunPengguna" $t
    }

    # 3. DataKelas
    $pKelas = Get-TablePath "DataKelas"
    if (-not (Test-Path $pKelas)) {
        $rows = New-Object System.Collections.ArrayList
        [void]$rows.Add((Make-Row @("KLS-202607-001", "7A", "7", "2026/2027", "Siti Aminah, S.Pd", 32, "Aktif")))
        [void]$rows.Add((Make-Row @("KLS-202607-002", "7B", "7", "2026/2027", "Budi Santoso, S.Pd", 32, "Aktif")))
        [void]$rows.Add((Make-Row @("KLS-202607-003", "8A", "8", "2026/2027", "Rina Marlina, M.Pd", 32, "Aktif")))
        [void]$rows.Add((Make-Row @("KLS-202607-004", "8B", "8", "2026/2027", "Hendra Wijaya, S.Pd", 32, "Aktif")))
        [void]$rows.Add((Make-Row @("KLS-202607-005", "9A", "9", "2026/2027", "Dewi Lestari, S.Pd", 32, "Aktif")))
        Save-Table "DataKelas" @{ headers = $HEADERS_KELAS; rows = $rows }
    } else {
        $t = Read-Table "DataKelas" $HEADERS_KELAS
        Save-Table "DataKelas" $t
    }

    # 4. DataGuru
    $pGuru = Get-TablePath "DataGuru"
    if (-not (Test-Path $pGuru)) {
        $rows = New-Object System.Collections.ArrayList
        $now = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ss")
        [void]$rows.Add((Make-Row @("GRU-202607-001", "198504122010012001", "Siti Aminah, S.Pd", "P", "Wali Kelas 7A / Guru IPA", "7A", "SMPN6-G-198504122010012001", "", "", "Aktif", $now)))
        [void]$rows.Add((Make-Row @("GRU-202607-002", "198207182009031002", "Budi Santoso, S.Pd", "L", "Wali Kelas 7B / Guru Matematika", "7B", "SMPN6-G-198207182009031002", "", "", "Aktif", $now)))
        [void]$rows.Add((Make-Row @("GRU-202607-003", "198811052014022003", "Rina Marlina, M.Pd", "P", "Wali Kelas 8A / Guru B. Indonesia", "8A", "SMPN6-G-198811052014022003", "", "", "Aktif", $now)))
        [void]$rows.Add((Make-Row @("GRU-202607-004", "199002142019031004", "Hendra Wijaya, S.Pd", "L", "Wali Kelas 8B / Guru PJOK", "8B", "SMPN6-G-199002142019031004", "", "", "Aktif", $now)))
        [void]$rows.Add((Make-Row @("GRU-202607-005", "198709222012122005", "Dewi Lestari, S.Pd", "P", "Wali Kelas 9A / Guru B. Inggris", "9A", "SMPN6-G-198709222012122005", "", "", "Aktif", $now)))
        Save-Table "DataGuru" @{ headers = $HEADERS_GURU; rows = $rows }
    } else {
        $t = Read-Table "DataGuru" $HEADERS_GURU
        Save-Table "DataGuru" $t
    }

    # 5. DataSiswa
    $pSiswa = Get-TablePath "DataSiswa"
    if (-not (Test-Path $pSiswa)) {
        $rows = New-Object System.Collections.ArrayList
        $now = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ss")
        $seedSiswa = @(
            @("SIS-202607-001", "0124567801", "Ahmad Fauzi", "L", "KLS-202607-001", "7A", "SMPN6-S-0124567801", "", "", "Aktif", "081275001101", $now),
            @("SIS-202607-002", "0124567802", "Aisyah Putri Ramadhani", "P", "KLS-202607-001", "7A", "SMPN6-S-0124567802", "", "", "Aktif", "081275001102", $now),
            @("SIS-202607-003", "0124567803", "Bagas Pratama", "L", "KLS-202607-001", "7A", "SMPN6-S-0124567803", "", "", "Aktif", "081275001103", $now),
            @("SIS-202607-004", "0124567804", "Citra Wulandari", "P", "KLS-202607-001", "7A", "SMPN6-S-0124567804", "", "", "Aktif", "081275001104", $now),
            @("SIS-202607-005", "0124567805", "Daffa Alfarizi", "L", "KLS-202607-002", "7B", "SMPN6-S-0124567805", "", "", "Aktif", "081275001105", $now),
            @("SIS-202607-006", "0124567806", "Elsa Febriani", "P", "KLS-202607-002", "7B", "SMPN6-S-0124567806", "", "", "Aktif", "081275001106", $now),
            @("SIS-202607-007", "0114567807", "Fajar Nugroho", "L", "KLS-202607-003", "8A", "SMPN6-S-0114567807", "", "", "Aktif", "081275001107", $now),
            @("SIS-202607-008", "0114567808", "Gita Permatasari", "P", "KLS-202607-003", "8A", "SMPN6-S-0114567808", "", "", "Aktif", "081275001108", $now),
            @("SIS-202607-009", "0114567809", "Hafiz Ramadhan", "L", "KLS-202607-004", "8B", "SMPN6-S-0114567809", "", "", "Aktif", "081275001109", $now),
            @("SIS-202607-010", "0104567810", "Intan Nuraini", "P", "KLS-202607-005", "9A", "SMPN6-S-0104567810", "", "", "Aktif", "081275001110", $now)
        )
        foreach ($s in $seedSiswa) { [void]$rows.Add((Make-Row $s)) }
        Save-Table "DataSiswa" @{ headers = $HEADERS_SISWA; rows = $rows }
    } else {
        $t = Read-Table "DataSiswa" $HEADERS_SISWA
        Save-Table "DataSiswa" $t
    }

    # 6. LogPresensi
    $pPres = Get-TablePath "LogPresensi"
    if (-not (Test-Path $pPres)) {
        $rows = New-Object System.Collections.ArrayList
        $today = (Get-Date).ToString("yyyy-MM-dd")
        $ymd = (Get-Date).ToString("yyyyMMdd")
        [void]$rows.Add((Make-Row @("PRS-$ymd-001", $today, "Guru", "GRU-202607-001", "198504122010012001", "Siti Aminah, S.Pd", "Wali Kelas 7A / Guru IPA", "06:54:12", "", "Hadir", 0, "Barcode", "-", "", "Scan pagi gerbang", "Kiosk")))
        [void]$rows.Add((Make-Row @("PRS-$ymd-002", $today, "Guru", "GRU-202607-002", "198207182009031002", "Budi Santoso, S.Pd", "Wali Kelas 7B / Guru Matematika", "07:08:40", "", "Hadir", 0, "Barcode", "-", "", "Scan pagi gerbang", "Kiosk")))
        [void]$rows.Add((Make-Row @("PRS-$ymd-003", $today, "Siswa", "SIS-202607-001", "0124567801", "Ahmad Fauzi", "7A", "07:05:18", "", "Hadir", 0, "Barcode", "-", "", "Scan masuk tepat waktu", "Kiosk")))
        [void]$rows.Add((Make-Row @("PRS-$ymd-004", $today, "Siswa", "SIS-202607-002", "0124567802", "Aisyah Putri Ramadhani", "7A", "07:10:02", "", "Hadir", 0, "Barcode", "-", "", "Scan masuk tepat waktu", "Kiosk")))
        [void]$rows.Add((Make-Row @("PRS-$ymd-005", $today, "Siswa", "SIS-202607-003", "0124567803", "Bagas Pratama", "7A", "07:32:15", "", "Terlambat", 17, "Barcode", "-", "", "Terlambat 17 menit", "Kiosk")))
        [void]$rows.Add((Make-Row @("PRS-$ymd-006", $today, "Siswa", "SIS-202607-006", "0124567806", "Elsa Febriani", "7B", "-", "-", "Sakit", 0, "Manual", "-", "", "Surat keterangan sakit dari orang tua", "Guru Piket")))
        Save-Table "LogPresensi" @{ headers = $HEADERS_PRESENSI; rows = $rows }
    } else {
        $t = Read-Table "LogPresensi" $HEADERS_PRESENSI
        Save-Table "LogPresensi" $t
    }

    # 7. LogMutasi
    $pMut = Get-TablePath "LogMutasi"
    if (-not (Test-Path $pMut)) {
        $rows = New-Object System.Collections.ArrayList
        $today = (Get-Date).ToString("yyyy-MM-dd")
        $ym = (Get-Date).ToString("yyyyMM")
        [void]$rows.Add((Make-Row @("MUT-$ym-001", $today, "Upload Kelas", "SIS-202607-001", "Ahmad Fauzi", "-", "7A", "Registrasi awal Tahun Ajaran 2026/2027", "Operator TU SMPN 6")))
        Save-Table "LogMutasi" @{ headers = $HEADERS_MUTASI; rows = $rows }
    } else {
        $t = Read-Table "LogMutasi" $HEADERS_MUTASI
        Save-Table "LogMutasi" $t
    }

    # 8. JadwalLibur
    $pLibur = Get-TablePath "JadwalLibur"
    if (-not (Test-Path $pLibur)) {
        $rows = New-Object System.Collections.ArrayList
        [void]$rows.Add((Make-Row @("LBR-202612-001", "2026-12-25", "Hari Raya Natal", "Libur Nasional")))
        Save-Table "JadwalLibur" @{ headers = $HEADERS_LIBUR; rows = $rows }
    } else {
        $t = Read-Table "JadwalLibur" $HEADERS_LIBUR
        Save-Table "JadwalLibur" $t
    }
}

# ==============================================================================
# CONVERTER ROW -> DTO OBJECTS
# ==============================================================================
function Row-ToKelas($r) {
    return @{
        id = [string]$r[$COL_KELAS.ID]
        nama = [string]$r[$COL_KELAS.NAMA]
        tingkat = [string]$r[$COL_KELAS.TINGKAT]
        tahunAjaran = [string]$r[$COL_KELAS.TAHUN_AJARAN]
        waliKelas = [string]$r[$COL_KELAS.WALI_KELAS]
        kapasitas = [int]$r[$COL_KELAS.KAPASITAS]
        status = [string]$r[$COL_KELAS.STATUS]
    }
}

function Row-ToSiswa($r, [bool]$includeFace = $false) {
    $hasFace = (-not [string]::IsNullOrWhiteSpace([string]$r[$COL_SISWA.FACE]))
    $dto = @{
        id = [string]$r[$COL_SISWA.ID]
        nisn = [string]$r[$COL_SISWA.NISN]
        nama = [string]$r[$COL_SISWA.NAMA]
        jk = [string]$r[$COL_SISWA.JK]
        idKelas = [string]$r[$COL_SISWA.ID_KELAS]
        namaKelas = [string]$r[$COL_SISWA.NAMA_KELAS]
        barcode = [string]$r[$COL_SISWA.BARCODE]
        foto = [string]$r[$COL_SISWA.FOTO]
        hasFace = $hasFace
        status = [string]$r[$COL_SISWA.STATUS]
        noOrtu = [string]$r[$COL_SISWA.NO_ORTU]
        terdaftarPada = [string]$r[$COL_SISWA.CREATED_AT]
    }
    if ($includeFace) {
        $dto["faceDescriptor"] = [string]$r[$COL_SISWA.FACE]
    }
    return $dto
}

function Row-ToGuru($r, [bool]$includeFace = $false) {
    $hasFace = (-not [string]::IsNullOrWhiteSpace([string]$r[$COL_GURU.FACE]))
    $dto = @{
        id = [string]$r[$COL_GURU.ID]
        nip = [string]$r[$COL_GURU.NIP]
        nama = [string]$r[$COL_GURU.NAMA]
        jk = [string]$r[$COL_GURU.JK]
        jabatan = [string]$r[$COL_GURU.JABATAN]
        kelasAmpuan = [string]$r[$COL_GURU.KELAS_AMPUAN]
        barcode = [string]$r[$COL_GURU.BARCODE]
        foto = [string]$r[$COL_GURU.FOTO]
        hasFace = $hasFace
        status = [string]$r[$COL_GURU.STATUS]
        terdaftarPada = [string]$r[$COL_GURU.CREATED_AT]
    }
    if ($includeFace) {
        $dto["faceDescriptor"] = [string]$r[$COL_GURU.FACE]
    }
    return $dto
}

function Row-ToPresensi($r) {
    return @{
        id = [string]$r[$COL_PRESENSI.ID]
        tanggal = [string]$r[$COL_PRESENSI.TANGGAL]
        kategori = [string]$r[$COL_PRESENSI.KATEGORI]
        idSubjek = [string]$r[$COL_PRESENSI.ID_SUBJEK]
        nomorInduk = [string]$r[$COL_PRESENSI.NOMOR_INDUK]
        nama = [string]$r[$COL_PRESENSI.NAMA]
        kelasJabatan = [string]$r[$COL_PRESENSI.KELAS_JABATAN]
        jamMasuk = [string]$r[$COL_PRESENSI.JAM_MASUK]
        jamPulang = [string]$r[$COL_PRESENSI.JAM_PULANG]
        status = [string]$r[$COL_PRESENSI.STATUS]
        menitTelat = [int]$r[$COL_PRESENSI.MENIT_TELAT]
        metodeMasuk = [string]$r[$COL_PRESENSI.METODE_MASUK]
        metodePulang = [string]$r[$COL_PRESENSI.METODE_PULANG]
        buktiFoto = [string]$r[$COL_PRESENSI.BUKTI_FOTO]
        keterangan = [string]$r[$COL_PRESENSI.KETERANGAN]
        dicatatOleh = [string]$r[$COL_PRESENSI.DICATAT_OLEH]
    }
}

function Row-ToMutasi($r) {
    return @{
        id = [string]$r[$COL_MUTASI.ID]
        tanggal = [string]$r[$COL_MUTASI.TANGGAL]
        jenis = [string]$r[$COL_MUTASI.JENIS]
        idSiswa = [string]$r[$COL_MUTASI.ID_SISWA]
        namaSiswa = [string]$r[$COL_MUTASI.NAMA_SISWA]
        kelasAsal = [string]$r[$COL_MUTASI.KELAS_ASAL]
        kelasTujuan = [string]$r[$COL_MUTASI.KELAS_TUJUAN]
        keterangan = [string]$r[$COL_MUTASI.KETERANGAN]
        operator = [string]$r[$COL_MUTASI.OPERATOR]
    }
}

function Parse-Minutes([string]$hhmm) {
    $parts = $hhmm.Split(":")
    if ($parts.Length -ge 2) {
        return ([int]$parts[0] * 60) + [int]$parts[1]
    }
    return 0
}

function Is-SchoolDay([string]$dateStr, $settingsMap, $liburTable) {
    $dt = [DateTime]::ParseExact($dateStr, "yyyy-MM-dd", [System.Globalization.CultureInfo]::InvariantCulture)
    $dow = [int]$dt.DayOfWeek
    if ($dow -eq 0) { $dow = 7 } # Minggu = 7
    $activeDays = ($settingsMap["HariAktif"] -split ",") | ForEach-Object { $_.Trim() }
    if ($activeDays -notcontains ([string]$dow)) { return $false }
    foreach ($lr in $liburTable.rows) {
        if ([string]$lr[$COL_LIBUR.TANGGAL] -eq $dateStr) { return $false }
    }
    return $true
}

# ==============================================================================
# HTTP REQUEST / RESPONSE HELPERS (TCP SOCKET ZERO-DEPENDENCY)
# ==============================================================================
function Read-RequestBody($request) {
    $body = [string]$request.BodyText
    if ([string]::IsNullOrWhiteSpace($body)) { return @{} }
    return ConvertFrom-SafeJson $body
}

function Get-StatusText([int]$code) {
    switch ($code) {
        200 { return "OK" }
        400 { return "Bad Request" }
        401 { return "Unauthorized" }
        403 { return "Forbidden" }
        404 { return "Not Found" }
        500 { return "Internal Server Error" }
        default { return "OK" }
    }
}

function Send-RawHttp($response, [int]$statusCode, [string]$contentType, [byte[]]$bytes) {
    $reason = Get-StatusText $statusCode
    $hdr = "HTTP/1.1 $statusCode $reason`r`nContent-Type: $contentType`r`nContent-Length: $($bytes.Length)`r`nCache-Control: no-store`r`nConnection: close`r`n`r`n"
    $hdrBytes = [System.Text.Encoding]::ASCII.GetBytes($hdr)
    $response.Stream.Write($hdrBytes, 0, $hdrBytes.Length)
    if ($bytes.Length -gt 0) {
        $response.Stream.Write($bytes, 0, $bytes.Length)
    }
    $response.Stream.Flush()
}

function Send-Json($response, $data, [int]$statusCode = 200) {
    $json = ConvertTo-SafeJson $data
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)
    Send-RawHttp $response $statusCode "application/json; charset=utf-8" $bytes
}

function Get-MimeType([string]$ext) {
    switch ($ext.ToLowerInvariant()) {
        ".html" { return "text/html; charset=utf-8" }
        ".css"  { return "text/css; charset=utf-8" }
        ".js"   { return "application/javascript; charset=utf-8" }
        ".json" { return "application/json; charset=utf-8" }
        ".svg"  { return "image/svg+xml" }
        ".png"  { return "image/png" }
        ".jpg"  { return "image/jpeg" }
        ".jpeg" { return "image/jpeg" }
        ".ico"  { return "image/x-icon" }
        default { return "application/octet-stream" }
    }
}

function Serve-StaticFile($response, [string]$urlPath) {
    $rel = $urlPath.TrimStart("/")
    if ([string]::IsNullOrWhiteSpace($rel)) { $rel = "index.html" }
    $rel = $rel -replace "/", "\"
    $fullPath = [System.IO.Path]::GetFullPath((Join-Path $script:RootDir $rel))
    if (-not $fullPath.StartsWith($script:RootDir)) {
        Send-RawHttp $response 403 "text/plain; charset=utf-8" ([System.Text.Encoding]::UTF8.GetBytes("Forbidden"))
        return
    }
    if (-not (Test-Path $fullPath -PathType Leaf)) {
        Send-RawHttp $response 404 "text/plain; charset=utf-8" ([System.Text.Encoding]::UTF8.GetBytes("Not Found"))
        return
    }
    $ext = [System.IO.Path]::GetExtension($fullPath)
    $bytes = [System.IO.File]::ReadAllBytes($fullPath)
    Send-RawHttp $response 200 (Get-MimeType $ext) $bytes
}

function Parse-HttpRequest($stream) {
    $ms = New-Object System.IO.MemoryStream
    $buf = New-Object byte[] 4096
    $headerEnd = -1
    while ($true) {
        $read = $stream.Read($buf, 0, $buf.Length)
        if ($read -le 0) { break }
        $ms.Write($buf, 0, $read)
        $arr = $ms.ToArray()
        for ($i = 0; $i -le ($arr.Length - 4); $i++) {
            if ($arr[$i] -eq 13 -and $arr[$i+1] -eq 10 -and $arr[$i+2] -eq 13 -and $arr[$i+3] -eq 10) {
                $headerEnd = $i
                break
            }
        }
        if ($headerEnd -ge 0) { break }
        if ($ms.Length -gt 65536) { break }
    }
    if ($headerEnd -lt 0) { return $null }

    $allBytes = $ms.ToArray()
    $headerText = [System.Text.Encoding]::ASCII.GetString($allBytes, 0, $headerEnd)
    $lines = $headerText -split "`r`n"
    if ($lines.Length -eq 0) { return $null }
    $reqParts = $lines[0].Split(" ")
    if ($reqParts.Length -lt 2) { return $null }

    $method = $reqParts[0].ToUpperInvariant()
    $rawTarget = $reqParts[1]
    $qIdx = $rawTarget.IndexOf("?")
    $absPath = if ($qIdx -ge 0) { $rawTarget.Substring(0, $qIdx) } else { $rawTarget }
    $absPath = [System.Uri]::UnescapeDataString($absPath)
    $qStr = if ($qIdx -ge 0) { $rawTarget.Substring($qIdx + 1) } else { "" }

    $qDict = @{}
    if ($qStr) {
        foreach ($pair in ($qStr -split "&")) {
            if (-not $pair) { continue }
            $eq = $pair.IndexOf("=")
            if ($eq -ge 0) {
                $k = [System.Uri]::UnescapeDataString(($pair.Substring(0, $eq) -replace "\+", " "))
                $v = [System.Uri]::UnescapeDataString(($pair.Substring($eq + 1) -replace "\+", " "))
                $qDict[$k] = $v
            } else {
                $qDict[[System.Uri]::UnescapeDataString($pair)] = ""
            }
        }
    }

    $contentLen = 0
    for ($i = 1; $i -lt $lines.Length; $i++) {
        $ln = $lines[$i]
        $col = $ln.IndexOf(":")
        if ($col -gt 0) {
            $hName = $ln.Substring(0, $col).Trim().ToLowerInvariant()
            $hVal = $ln.Substring($col + 1).Trim()
            if ($hName -eq "content-length") {
                [void][int]::TryParse($hVal, [ref]$contentLen)
            }
        }
    }

    $bodyStart = $headerEnd + 4
    $bodyBytes = New-Object System.IO.MemoryStream
    $already = $allBytes.Length - $bodyStart
    if ($already -gt 0) {
        $take = [Math]::Min($already, $contentLen)
        $bodyBytes.Write($allBytes, $bodyStart, $take)
    }
    while ($bodyBytes.Length -lt $contentLen) {
        $need = [Math]::Min($buf.Length, $contentLen - [int]$bodyBytes.Length)
        $r = $stream.Read($buf, 0, $need)
        if ($r -le 0) { break }
        $bodyBytes.Write($buf, 0, $r)
    }
    $bodyText = if ($contentLen -gt 0) { [System.Text.Encoding]::UTF8.GetString($bodyBytes.ToArray()) } else { "" }

    return @{
        HttpMethod = $method
        Url = @{ AbsolutePath = $absPath }
        QueryString = $qDict
        BodyText = $bodyText
    }
}

# ==============================================================================
# API ROUTER
# ==============================================================================
function Handle-Api($context) {
    $req = $context.Request
    $res = $context.Response
    $path = $req.Url.AbsolutePath.ToLowerInvariant()
    $method = $req.HttpMethod.ToUpperInvariant()
    $q = $req.QueryString

    [System.Threading.Monitor]::Enter($script:DbLock)
    try {
        # ---------------- HEALTH ----------------
        if ($path -eq "/api/health" -and $method -eq "GET") {
            Send-Json $res @{ ok = $true; server = "PowerShell-ZeroInstall"; time = (Get-Date).ToString("o") }
            return
        }

        # ---------------- AUTH ----------------
        if ($path -eq "/api/auth/login" -and $method -eq "POST") {
            $body = Read-RequestBody $req
            $u = [string]$body["username"]
            $p = [string]$body["password"]
            $hash = Get-Sha256Hash $p
            $tAkun = Read-Table "AkunPengguna" $HEADERS_AKUN
            foreach ($r in $tAkun.rows) {
                if ([string]$r[$COL_AKUN.USERNAME] -eq $u -and [string]$r[$COL_AKUN.PASSWORD_HASH] -eq $hash -and [string]$r[$COL_AKUN.STATUS] -eq "Aktif") {
                    Send-Json $res @{
                        ok = $true
                        user = @{
                            id = [string]$r[$COL_AKUN.ID]
                            username = [string]$r[$COL_AKUN.USERNAME]
                            namaTampil = [string]$r[$COL_AKUN.NAMA_TAMPIL]
                            peran = [string]$r[$COL_AKUN.PERAN]
                            kelasBinaan = [string]$r[$COL_AKUN.KELAS_BINAAN]
                        }
                    }
                    return
                }
            }
            Send-Json $res @{ ok = $false; message = "Username atau password salah / akun nonaktif." } 401
            return
        }

        if ($path -eq "/api/auth/verify-pin" -and $method -eq "POST") {
            $body = Read-RequestBody $req
            $pin = [string]$body["pin"]
            $tSet = Read-Table "PengaturanSekolah" $HEADERS_SETTING
            $map = Get-SettingsMap $tSet
            if ($pin -eq $map["PinKiosk"]) {
                Send-Json $res @{ ok = $true }
            } else {
                Send-Json $res @{ ok = $false; message = "PIN Kiosk salah." } 401
            }
            return
        }

        # ---------------- DASHBOARD ----------------
        if ($path -eq "/api/dashboard" -and $method -eq "GET") {
            $today = (Get-Date).ToString("yyyy-MM-dd")
            if ($q["date"]) { $today = [string]$q["date"] }
            $tSiswa = Read-Table "DataSiswa" $HEADERS_SISWA
            $tGuru = Read-Table "DataGuru" $HEADERS_GURU
            $tKelas = Read-Table "DataKelas" $HEADERS_KELAS
            $tPres = Read-Table "LogPresensi" $HEADERS_PRESENSI

            $activeSiswa = @($tSiswa.rows | Where-Object { [string]$_[$COL_SISWA.STATUS] -eq "Aktif" })
            $activeGuru = @($tGuru.rows | Where-Object { [string]$_[$COL_GURU.STATUS] -eq "Aktif" })
            $todayLogs = @($tPres.rows | Where-Object { [string]$_[$COL_PRESENSI.TANGGAL] -eq $today })

            $sStats = @{ Hadir = 0; Terlambat = 0; Izin = 0; Sakit = 0; Dispen = 0; Alfa = 0; BelumScan = 0 }
            $gStats = @{ Hadir = 0; Terlambat = 0; Izin = 0; Sakit = 0; Dispen = 0; Alfa = 0; BelumScan = 0 }
            $sMap = @{}
            $gMap = @{}
            foreach ($log in $todayLogs) {
                $kat = [string]$log[$COL_PRESENSI.KATEGORI]
                $sid = [string]$log[$COL_PRESENSI.ID_SUBJEK]
                $st = [string]$log[$COL_PRESENSI.STATUS]
                if ($kat -eq "Siswa") { $sMap[$sid] = $st }
                elseif ($kat -eq "Guru") { $gMap[$sid] = $st }
            }
            foreach ($s in $activeSiswa) {
                $sid = [string]$s[$COL_SISWA.ID]
                if ($sMap.ContainsKey($sid)) {
                    $st = $sMap[$sid]
                    if ($sStats.ContainsKey($st)) { $sStats[$st]++ }
                } else { $sStats.BelumScan++ }
            }
            foreach ($g in $activeGuru) {
                $gid = [string]$g[$COL_GURU.ID]
                if ($gMap.ContainsKey($gid)) {
                    $st = $gMap[$gid]
                    if ($gStats.ContainsKey($st)) { $gStats[$st]++ }
                } else { $gStats.BelumScan++ }
            }

            $faceSiswaCount = (@($activeSiswa | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_[$COL_SISWA.FACE]) })).Count
            $faceGuruCount = (@($activeGuru | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_[$COL_GURU.FACE]) })).Count

            # 7-day trend
            $trend = New-Object System.Collections.ArrayList
            for ($i = 6; $i -ge 0; $i--) {
                $dStr = (Get-Date).AddDays(-$i).ToString("yyyy-MM-dd")
                $dLbl = (Get-Date).AddDays(-$i).ToString("dd/MM")
                $dLogs = @($tPres.rows | Where-Object { [string]$_[$COL_PRESENSI.TANGGAL] -eq $dStr })
                $hadirC = (@($dLogs | Where-Object { [string]$_[$COL_PRESENSI.STATUS] -eq "Hadir" })).Count
                $telatC = (@($dLogs | Where-Object { [string]$_[$COL_PRESENSI.STATUS] -eq "Terlambat" })).Count
                $absenC = (@($dLogs | Where-Object { @("Izin","Sakit","Alfa") -contains [string]$_[$COL_PRESENSI.STATUS] })).Count
                [void]$trend.Add(@{ tanggal = $dStr; label = $dLbl; hadir = $hadirC; terlambat = $telatC; tidakHadir = $absenC })
            }

            # Per class summary today
            $classSummary = New-Object System.Collections.ArrayList
            foreach ($k in $tKelas.rows) {
                $kName = [string]$k[$COL_KELAS.NAMA]
                if ([string]$k[$COL_KELAS.STATUS] -ne "Aktif") { continue }
                $kSiswa = @($activeSiswa | Where-Object { [string]$_[$COL_SISWA.NAMA_KELAS] -eq $kName })
                $kHadir = 0; $kTelat = 0; $kAbsen = 0; $kBelum = 0
                foreach ($ks in $kSiswa) {
                    $sid = [string]$ks[$COL_SISWA.ID]
                    if ($sMap.ContainsKey($sid)) {
                        $st = $sMap[$sid]
                        if ($st -eq "Hadir") { $kHadir++ }
                        elseif ($st -eq "Terlambat") { $kTelat++ }
                        else { $kAbsen++ }
                    } else { $kBelum++ }
                }
                [void]$classSummary.Add(@{
                    kelas = $kName; total = $kSiswa.Count; hadir = $kHadir; terlambat = $kTelat; izinSakitAlfa = $kAbsen; belumScan = $kBelum
                })
            }

            # Recent feed (latest 10 today or overall)
            $recentList = New-Object System.Collections.ArrayList
            $sorted = $todayLogs
            if ($sorted.Count -eq 0) { $sorted = $tPres.rows }
            $takeCount = [Math]::Min(10, $sorted.Count)
            for ($idx = $sorted.Count - 1; $idx -ge ($sorted.Count - $takeCount); $idx--) {
                [void]$recentList.Add((Row-ToPresensi $sorted[$idx]))
            }

            Send-Json $res @{
                ok = $true
                date = $today
                totals = @{
                    siswaAktif = $activeSiswa.Count
                    guruAktif = $activeGuru.Count
                    kelasAktif = (@($tKelas.rows | Where-Object { [string]$_[$COL_KELAS.STATUS] -eq "Aktif" })).Count
                    wajahSiswa = $faceSiswaCount
                    wajahGuru = $faceGuruCount
                }
                siswaStats = $sStats
                guruStats = $gStats
                trend = $trend
                classSummary = $classSummary
                recentFeed = $recentList
            }
            return
        }

        # ---------------- CLASSES ----------------
        if ($path -eq "/api/classes") {
            $tKelas = Read-Table "DataKelas" $HEADERS_KELAS
            $tSiswa = Read-Table "DataSiswa" $HEADERS_SISWA
            if ($method -eq "GET") {
                $list = New-Object System.Collections.ArrayList
                foreach ($r in $tKelas.rows) {
                    $dto = Row-ToKelas $r
                    $kName = $dto.nama
                    $kSiswa = @($tSiswa.rows | Where-Object { [string]$_[$COL_SISWA.NAMA_KELAS] -eq $kName -and [string]$_[$COL_SISWA.STATUS] -eq "Aktif" })
                    $dto["jumlahSiswa"] = $kSiswa.Count
                    $dto["jumlahL"] = (@($kSiswa | Where-Object { [string]$_[$COL_SISWA.JK] -eq "L" })).Count
                    $dto["jumlahP"] = (@($kSiswa | Where-Object { [string]$_[$COL_SISWA.JK] -eq "P" })).Count
                    [void]$list.Add($dto)
                }
                Send-Json $res @{ ok = $true; items = $list }
                return
            }
            if ($method -eq "POST") {
                $b = Read-RequestBody $req
                $nama = ([string]$b["nama"]).Trim()
                if ([string]::IsNullOrWhiteSpace($nama)) { Send-Json $res @{ ok = $false; message = "Nama kelas wajib diisi." } 400; return }
                foreach ($r in $tKelas.rows) {
                    if (([string]$r[$COL_KELAS.NAMA]).ToUpperInvariant() -eq $nama.ToUpperInvariant() -and [string]$r[$COL_KELAS.ID] -ne [string]$b["id"]) {
                        Send-Json $res @{ ok = $false; message = "Nama kelas $nama sudah terdaftar." } 400; return
                    }
                }
                $tSet = Read-Table "PengaturanSekolah" $HEADERS_SETTING
                $sMap = Get-SettingsMap $tSet
                $ta = if ($b["tahunAjaran"]) { [string]$b["tahunAjaran"] } else { $sMap["TahunAjaran"] }
                $tingkat = if ($b["tingkat"]) { [string]$b["tingkat"] } else { ($nama -replace "[^0-9]", "") }
                if ([string]::IsNullOrWhiteSpace($tingkat)) { $tingkat = "7" }
                $wali = [string]$b["waliKelas"]
                $kap = if ($b["kapasitas"]) { [int]$b["kapasitas"] } else { 32 }
                $st = if ($b["status"]) { [string]$b["status"] } else { "Aktif" }

                if ($b["id"]) {
                    $found = $false
                    for ($i = 0; $i -lt $tKelas.rows.Count; $i++) {
                        if ([string]$tKelas.rows[$i][$COL_KELAS.ID] -eq [string]$b["id"]) {
                            $oldName = [string]$tKelas.rows[$i][$COL_KELAS.NAMA]
                            $tKelas.rows[$i][$COL_KELAS.NAMA] = $nama
                            $tKelas.rows[$i][$COL_KELAS.TINGKAT] = $tingkat
                            $tKelas.rows[$i][$COL_KELAS.TAHUN_AJARAN] = $ta
                            $tKelas.rows[$i][$COL_KELAS.WALI_KELAS] = $wali
                            $tKelas.rows[$i][$COL_KELAS.KAPASITAS] = $kap
                            $tKelas.rows[$i][$COL_KELAS.STATUS] = $st
                            $found = $true
                            if ($oldName -ne $nama) {
                                foreach ($sr in $tSiswa.rows) {
                                    if ([string]$sr[$COL_SISWA.ID_KELAS] -eq [string]$b["id"]) {
                                        $sr[$COL_SISWA.NAMA_KELAS] = $nama
                                    }
                                }
                                Save-Table "DataSiswa" $tSiswa
                            }
                            break
                        }
                    }
                    if (-not $found) { Send-Json $res @{ ok = $false; message = "Kelas tidak ditemukan." } 404; return }
                } else {
                    $ym = (Get-Date).ToString("yyyyMM")
                    $newId = New-SequentialId "KLS" $ym $tKelas.rows $COL_KELAS.ID
                    [void]$tKelas.rows.Add((Make-Row @($newId, $nama, $tingkat, $ta, $wali, $kap, $st)))
                }
                Save-Table "DataKelas" $tKelas
                Send-Json $res @{ ok = $true }
                return
            }
            if ($method -eq "DELETE") {
                $id = [string]$q["id"]
                $hasSiswa = $false
                foreach ($sr in $tSiswa.rows) {
                    if ([string]$sr[$COL_SISWA.ID_KELAS] -eq $id -and [string]$sr[$COL_SISWA.STATUS] -eq "Aktif") { $hasSiswa = $true; break }
                }
                if ($hasSiswa) {
                    Send-Json $res @{ ok = $false; message = "Tidak dapat menghapus kelas yang masih memiliki siswa aktif. Pindahkan atau mutasikan siswa terlebih dahulu." } 400
                    return
                }
                $newRows = New-Object System.Collections.ArrayList
                foreach ($r in $tKelas.rows) {
                    if ([string]$r[$COL_KELAS.ID] -ne $id) { [void]$newRows.Add($r) }
                }
                $tKelas.rows = $newRows
                Save-Table "DataKelas" $tKelas
                Send-Json $res @{ ok = $true }
                return
            }
        }

        # ---------------- STUDENTS ----------------
        if ($path -eq "/api/students") {
            $tSiswa = Read-Table "DataSiswa" $HEADERS_SISWA
            $tKelas = Read-Table "DataKelas" $HEADERS_KELAS
            if ($method -eq "GET") {
                $search = ([string]$q["search"]).Trim().ToLowerInvariant()
                $kelasF = [string]$q["kelas"]
                $statusF = [string]$q["status"]
                $limit = if ($q["limit"]) { [int]$q["limit"] } else { 25 }
                $offset = if ($q["offset"]) { [int]$q["offset"] } else { 0 }

                $filtered = New-Object System.Collections.ArrayList
                foreach ($r in $tSiswa.rows) {
                    $st = [string]$r[$COL_SISWA.STATUS]
                    $kl = [string]$r[$COL_SISWA.NAMA_KELAS]
                    if ($statusF -and $statusF -ne "Semua" -and $st -ne $statusF) { continue }
                    if ($kelasF -and $kelasF -ne "Semua" -and $kl -ne $kelasF) { continue }
                    if ($search) {
                        $hay = (([string]$r[$COL_SISWA.NAMA]) + " " + ([string]$r[$COL_SISWA.NISN]) + " " + ([string]$r[$COL_SISWA.BARCODE]) + " " + $kl).ToLowerInvariant()
                        if (-not $hay.Contains($search)) { continue }
                    }
                    [void]$filtered.Add((Row-ToSiswa $r $false))
                }
                $total = $filtered.Count
                $paged = New-Object System.Collections.ArrayList
                $endIdx = [Math]::Min($offset + $limit, $total)
                for ($i = $offset; $i -lt $endIdx; $i++) { [void]$paged.Add($filtered[$i]) }
                Send-Json $res @{ ok = $true; items = $paged; total = $total; limit = $limit; offset = $offset }
                return
            }
            if ($method -eq "POST") {
                $b = Read-RequestBody $req
                $nisn = ([string]$b["nisn"]).Trim()
                $nama = ([string]$b["nama"]).Trim()
                $jk = if ($b["jk"] -eq "P") { "P" } else { "L" }
                $kelasName = ([string]$b["namaKelas"]).Trim()
                $status = if ($b["status"]) { [string]$b["status"] } else { "Aktif" }
                $noOrtu = [string]$b["noOrtu"]
                $foto = [string]$b["foto"]

                if ([string]::IsNullOrWhiteSpace($nisn) -or [string]::IsNullOrWhiteSpace($nama) -or [string]::IsNullOrWhiteSpace($kelasName)) {
                    Send-Json $res @{ ok = $false; message = "NISN, Nama Lengkap, dan Kelas wajib diisi." } 400; return
                }
                # Cari IDKelas
                $idKelas = ""
                foreach ($kr in $tKelas.rows) {
                    if (([string]$kr[$COL_KELAS.NAMA]).ToUpperInvariant() -eq $kelasName.ToUpperInvariant()) {
                        $idKelas = [string]$kr[$COL_KELAS.ID]
                        $kelasName = [string]$kr[$COL_KELAS.NAMA]
                        break
                    }
                }
                if ([string]::IsNullOrWhiteSpace($idKelas)) {
                    Send-Json $res @{ ok = $false; message = "Kelas '$kelasName' belum terdaftar di Master Kelas." } 400; return
                }

                # Cek duplikat NISN
                foreach ($sr in $tSiswa.rows) {
                    if ([string]$sr[$COL_SISWA.NISN] -eq $nisn -and [string]$sr[$COL_SISWA.ID] -ne [string]$b["id"]) {
                        Send-Json $res @{ ok = $false; message = "NISN $nisn sudah terdaftar atas nama $($sr[$COL_SISWA.NAMA])." } 400; return
                    }
                }

                $barcode = if ($b["barcode"]) { ([string]$b["barcode"]).Trim() } else { "SMPN6-S-$nisn" }
                if ($b["id"]) {
                    $found = $false
                    for ($i = 0; $i -lt $tSiswa.rows.Count; $i++) {
                        if ([string]$tSiswa.rows[$i][$COL_SISWA.ID] -eq [string]$b["id"]) {
                            $oldKelas = [string]$tSiswa.rows[$i][$COL_SISWA.NAMA_KELAS]
                            $oldStatus = [string]$tSiswa.rows[$i][$COL_SISWA.STATUS]
                            $tSiswa.rows[$i][$COL_SISWA.NISN] = $nisn
                            $tSiswa.rows[$i][$COL_SISWA.NAMA] = $nama
                            $tSiswa.rows[$i][$COL_SISWA.JK] = $jk
                            $tSiswa.rows[$i][$COL_SISWA.ID_KELAS] = $idKelas
                            $tSiswa.rows[$i][$COL_SISWA.NAMA_KELAS] = $kelasName
                            $tSiswa.rows[$i][$COL_SISWA.BARCODE] = $barcode
                            if ($foto) { $tSiswa.rows[$i][$COL_SISWA.FOTO] = $foto }
                            $tSiswa.rows[$i][$COL_SISWA.STATUS] = $status
                            $tSiswa.rows[$i][$COL_SISWA.NO_ORTU] = $noOrtu
                            $found = $true
                            if ($oldKelas -ne $kelasName -or $oldStatus -ne $status) {
                                $tMut = Read-Table "LogMutasi" $HEADERS_MUTASI
                                $ym = (Get-Date).ToString("yyyyMM")
                                $mId = New-SequentialId "MUT" $ym $tMut.rows $COL_MUTASI.ID
                                $jMut = if ($status -ne "Aktif") { $status } else { "Pindah Kelas" }
                                $tuj = if ($status -ne "Aktif") { $status } else { $kelasName }
                                [void]$tMut.rows.Add((Make-Row @($mId, (Get-Date).ToString("yyyy-MM-dd"), $jMut, [string]$b["id"], $nama, $oldKelas, $tuj, "Pembaruan data siswa", ([string]$b["operator"]))))
                                Save-Table "LogMutasi" $tMut
                            }
                            break
                        }
                    }
                    if (-not $found) { Send-Json $res @{ ok = $false; message = "Siswa tidak ditemukan." } 404; return }
                } else {
                    $ym = (Get-Date).ToString("yyyyMM")
                    $newId = New-SequentialId "SIS" $ym $tSiswa.rows $COL_SISWA.ID
                    $now = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ss")
                    [void]$tSiswa.rows.Add((Make-Row @($newId, $nisn, $nama, $jk, $idKelas, $kelasName, $barcode, $foto, "", $status, $noOrtu, $now)))
                }
                Save-Table "DataSiswa" $tSiswa
                Send-Json $res @{ ok = $true }
                return
            }
            if ($method -eq "DELETE") {
                $id = [string]$q["id"]
                $newRows = New-Object System.Collections.ArrayList
                foreach ($r in $tSiswa.rows) {
                    if ([string]$r[$COL_SISWA.ID] -ne $id) { [void]$newRows.Add($r) }
                }
                $tSiswa.rows = $newRows
                Save-Table "DataSiswa" $tSiswa
                Send-Json $res @{ ok = $true }
                return
            }
        }

        # ---------------- BULK UPLOAD SISWA PER KELAS ----------------
        if ($path -eq "/api/students/bulk" -and $method -eq "POST") {
            $b = Read-RequestBody $req
            $rowsIn = $b["rows"]
            $targetClass = ([string]$b["targetClass"]).Trim()
            $operator = if ($b["operator"]) { [string]$b["operator"] } else { "Operator" }

            $tSiswa = Read-Table "DataSiswa" $HEADERS_SISWA
            $tKelas = Read-Table "DataKelas" $HEADERS_KELAS
            $tMut = Read-Table "LogMutasi" $HEADERS_MUTASI
            $tSet = Read-Table "PengaturanSekolah" $HEADERS_SETTING
            $sMap = Get-SettingsMap $tSet

            $inserted = 0; $updated = 0; $skipped = 0
            $ym = (Get-Date).ToString("yyyyMM")
            $today = (Get-Date).ToString("yyyy-MM-dd")
            $now = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ss")

            foreach ($item in $rowsIn) {
                $nisn = ([string]$item["nisn"]).Trim()
                $nama = ([string]$item["nama"]).Trim()
                if ([string]::IsNullOrWhiteSpace($nisn) -or [string]::IsNullOrWhiteSpace($nama)) { $skipped++; continue }
                $jkRaw = ([string]$item["jk"]).Trim().ToUpperInvariant()
                $jk = if ($jkRaw.StartsWith("P") -or $jkRaw -eq "W") { "P" } else { "L" }
                $kName = if ($targetClass -and $targetClass -ne "__FROM_FILE__") { $targetClass } else { ([string]$item["kelas"]).Trim() }
                if ([string]::IsNullOrWhiteSpace($kName)) { $skipped++; continue }
                $noOrtu = [string]$item["noOrtu"]

                # Cari atau buat kelas otomatis
                $idKelas = ""
                foreach ($kr in $tKelas.rows) {
                    if (([string]$kr[$COL_KELAS.NAMA]).ToUpperInvariant() -eq $kName.ToUpperInvariant()) {
                        $idKelas = [string]$kr[$COL_KELAS.ID]
                        $kName = [string]$kr[$COL_KELAS.NAMA]
                        break
                    }
                }
                if ([string]::IsNullOrWhiteSpace($idKelas)) {
                    $idKelas = New-SequentialId "KLS" $ym $tKelas.rows $COL_KELAS.ID
                    $tingkat = ($kName -replace "[^0-9]", "")
                    if ([string]::IsNullOrWhiteSpace($tingkat)) { $tingkat = "7" }
                    [void]$tKelas.rows.Add((Make-Row @($idKelas, $kName, $tingkat, $sMap["TahunAjaran"], "-", 32, "Aktif")))
                }

                # Cek existing by NISN
                $existingIdx = -1
                for ($i = 0; $i -lt $tSiswa.rows.Count; $i++) {
                    if ([string]$tSiswa.rows[$i][$COL_SISWA.NISN] -eq $nisn) { $existingIdx = $i; break }
                }

                if ($existingIdx -ge 0) {
                    $oldK = [string]$tSiswa.rows[$existingIdx][$COL_SISWA.NAMA_KELAS]
                    $sid = [string]$tSiswa.rows[$existingIdx][$COL_SISWA.ID]
                    $tSiswa.rows[$existingIdx][$COL_SISWA.NAMA] = $nama
                    $tSiswa.rows[$existingIdx][$COL_SISWA.JK] = $jk
                    $tSiswa.rows[$existingIdx][$COL_SISWA.ID_KELAS] = $idKelas
                    $tSiswa.rows[$existingIdx][$COL_SISWA.NAMA_KELAS] = $kName
                    $tSiswa.rows[$existingIdx][$COL_SISWA.STATUS] = "Aktif"
                    if ($noOrtu) { $tSiswa.rows[$existingIdx][$COL_SISWA.NO_ORTU] = $noOrtu }
                    if ($oldK -ne $kName) {
                        $mId = New-SequentialId "MUT" $ym $tMut.rows $COL_MUTASI.ID
                        [void]$tMut.rows.Add((Make-Row @($mId, $today, "Upload Kelas", $sid, $nama, $oldK, $kName, "Mutasi/penempatan lewat upload Excel", $operator)))
                    }
                    $updated++
                } else {
                    $newId = New-SequentialId "SIS" $ym $tSiswa.rows $COL_SISWA.ID
                    $bc = "SMPN6-S-$nisn"
                    [void]$tSiswa.rows.Add((Make-Row @($newId, $nisn, $nama, $jk, $idKelas, $kName, $bc, "", "", "Aktif", $noOrtu, $now)))
                    $mId = New-SequentialId "MUT" $ym $tMut.rows $COL_MUTASI.ID
                    [void]$tMut.rows.Add((Make-Row @($mId, $today, "Upload Kelas", $newId, $nama, "-", $kName, "Upload siswa baru per kelas", $operator)))
                    $inserted++
                }
            }
            Save-Table "DataKelas" $tKelas
            Save-Table "DataSiswa" $tSiswa
            Save-Table "LogMutasi" $tMut
            Send-Json $res @{ ok = $true; inserted = $inserted; updated = $updated; skipped = $skipped }
            return
        }

        # ---------------- TEACHERS ----------------
        if ($path -eq "/api/teachers") {
            $tGuru = Read-Table "DataGuru" $HEADERS_GURU
            if ($method -eq "GET") {
                $search = ([string]$q["search"]).Trim().ToLowerInvariant()
                $statusF = [string]$q["status"]
                $limit = if ($q["limit"]) { [int]$q["limit"] } else { 25 }
                $offset = if ($q["offset"]) { [int]$q["offset"] } else { 0 }

                $filtered = New-Object System.Collections.ArrayList
                foreach ($r in $tGuru.rows) {
                    $st = [string]$r[$COL_GURU.STATUS]
                    if ($statusF -and $statusF -ne "Semua" -and $st -ne $statusF) { continue }
                    if ($search) {
                        $hay = (([string]$r[$COL_GURU.NAMA]) + " " + ([string]$r[$COL_GURU.NIP]) + " " + ([string]$r[$COL_GURU.JABATAN]) + " " + ([string]$r[$COL_GURU.BARCODE])).ToLowerInvariant()
                        if (-not $hay.Contains($search)) { continue }
                    }
                    [void]$filtered.Add((Row-ToGuru $r $false))
                }
                $total = $filtered.Count
                $paged = New-Object System.Collections.ArrayList
                $endIdx = [Math]::Min($offset + $limit, $total)
                for ($i = $offset; $i -lt $endIdx; $i++) { [void]$paged.Add($filtered[$i]) }
                Send-Json $res @{ ok = $true; items = $paged; total = $total; limit = $limit; offset = $offset }
                return
            }
            if ($method -eq "POST") {
                $b = Read-RequestBody $req
                $nip = ([string]$b["nip"]).Trim()
                $nama = ([string]$b["nama"]).Trim()
                $jk = if ($b["jk"] -eq "P") { "P" } else { "L" }
                $jabatan = ([string]$b["jabatan"]).Trim()
                $kelasAmpuan = ([string]$b["kelasAmpuan"]).Trim()
                $status = if ($b["status"]) { [string]$b["status"] } else { "Aktif" }
                $foto = [string]$b["foto"]

                if ([string]::IsNullOrWhiteSpace($nip) -or [string]::IsNullOrWhiteSpace($nama)) {
                    Send-Json $res @{ ok = $false; message = "NIP/NUPTK dan Nama Guru wajib diisi." } 400; return
                }
                foreach ($gr in $tGuru.rows) {
                    if ([string]$gr[$COL_GURU.NIP] -eq $nip -and [string]$gr[$COL_GURU.ID] -ne [string]$b["id"]) {
                        Send-Json $res @{ ok = $false; message = "NIP $nip sudah terdaftar." } 400; return
                    }
                }
                $barcode = if ($b["barcode"]) { ([string]$b["barcode"]).Trim() } else { "SMPN6-G-$nip" }
                if ($b["id"]) {
                    $found = $false
                    for ($i = 0; $i -lt $tGuru.rows.Count; $i++) {
                        if ([string]$tGuru.rows[$i][$COL_GURU.ID] -eq [string]$b["id"]) {
                            $tGuru.rows[$i][$COL_GURU.NIP] = $nip
                            $tGuru.rows[$i][$COL_GURU.NAMA] = $nama
                            $tGuru.rows[$i][$COL_GURU.JK] = $jk
                            $tGuru.rows[$i][$COL_GURU.JABATAN] = $jabatan
                            $tGuru.rows[$i][$COL_GURU.KELAS_AMPUAN] = $kelasAmpuan
                            $tGuru.rows[$i][$COL_GURU.BARCODE] = $barcode
                            if ($foto) { $tGuru.rows[$i][$COL_GURU.FOTO] = $foto }
                            $tGuru.rows[$i][$COL_GURU.STATUS] = $status
                            $found = $true
                            break
                        }
                    }
                    if (-not $found) { Send-Json $res @{ ok = $false; message = "Guru tidak ditemukan." } 404; return }
                } else {
                    $ym = (Get-Date).ToString("yyyyMM")
                    $newId = New-SequentialId "GRU" $ym $tGuru.rows $COL_GURU.ID
                    $now = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ss")
                    [void]$tGuru.rows.Add((Make-Row @($newId, $nip, $nama, $jk, $jabatan, $kelasAmpuan, $barcode, $foto, "", $status, $now)))
                }
                Save-Table "DataGuru" $tGuru
                Send-Json $res @{ ok = $true }
                return
            }
            if ($method -eq "DELETE") {
                $id = [string]$q["id"]
                $newRows = New-Object System.Collections.ArrayList
                foreach ($r in $tGuru.rows) {
                    if ([string]$r[$COL_GURU.ID] -ne $id) { [void]$newRows.Add($r) }
                }
                $tGuru.rows = $newRows
                Save-Table "DataGuru" $tGuru
                Send-Json $res @{ ok = $true }
                return
            }
        }

        if ($path -eq "/api/teachers/bulk" -and $method -eq "POST") {
            $b = Read-RequestBody $req
            $rowsIn = $b["rows"]
            $tGuru = Read-Table "DataGuru" $HEADERS_GURU
            $ym = (Get-Date).ToString("yyyyMM")
            $now = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ss")
            $inserted = 0; $updated = 0; $skipped = 0
            foreach ($item in $rowsIn) {
                $nip = ([string]$item["nip"]).Trim()
                $nama = ([string]$item["nama"]).Trim()
                if ([string]::IsNullOrWhiteSpace($nip) -or [string]::IsNullOrWhiteSpace($nama)) { $skipped++; continue }
                $jkRaw = ([string]$item["jk"]).Trim().ToUpperInvariant()
                $jk = if ($jkRaw.StartsWith("P") -or $jkRaw -eq "W") { "P" } else { "L" }
                $jab = if ($item["jabatan"]) { [string]$item["jabatan"] } else { "Guru Mapel" }
                $amp = [string]$item["kelasAmpuan"]
                $existingIdx = -1
                for ($i = 0; $i -lt $tGuru.rows.Count; $i++) {
                    if ([string]$tGuru.rows[$i][$COL_GURU.NIP] -eq $nip) { $existingIdx = $i; break }
                }
                if ($existingIdx -ge 0) {
                    $tGuru.rows[$existingIdx][$COL_GURU.NAMA] = $nama
                    $tGuru.rows[$existingIdx][$COL_GURU.JK] = $jk
                    $tGuru.rows[$existingIdx][$COL_GURU.JABATAN] = $jab
                    $tGuru.rows[$existingIdx][$COL_GURU.KELAS_AMPUAN] = $amp
                    $tGuru.rows[$existingIdx][$COL_GURU.STATUS] = "Aktif"
                    $updated++
                } else {
                    $newId = New-SequentialId "GRU" $ym $tGuru.rows $COL_GURU.ID
                    [void]$tGuru.rows.Add((Make-Row @($newId, $nip, $nama, $jk, $jab, $amp, "SMPN6-G-$nip", "", "", "Aktif", $now)))
                    $inserted++
                }
            }
            Save-Table "DataGuru" $tGuru
            Send-Json $res @{ ok = $true; inserted = $inserted; updated = $updated; skipped = $skipped }
            return
        }

        # ---------------- FACES ----------------
        if ($path -eq "/api/faces/descriptors" -and $method -eq "GET") {
            $tSiswa = Read-Table "DataSiswa" $HEADERS_SISWA
            $tGuru = Read-Table "DataGuru" $HEADERS_GURU
            $items = New-Object System.Collections.ArrayList
            foreach ($r in $tSiswa.rows) {
                if ([string]$r[$COL_SISWA.STATUS] -ne "Aktif") { continue }
                $fd = [string]$r[$COL_SISWA.FACE]
                if (-not [string]::IsNullOrWhiteSpace($fd)) {
                    [void]$items.Add(@{
                        kategori = "Siswa"; id = [string]$r[$COL_SISWA.ID]; nomorInduk = [string]$r[$COL_SISWA.NISN]
                        nama = [string]$r[$COL_SISWA.NAMA]; info = [string]$r[$COL_SISWA.NAMA_KELAS]
                        barcode = [string]$r[$COL_SISWA.BARCODE]; descriptor = $fd
                    })
                }
            }
            foreach ($r in $tGuru.rows) {
                if ([string]$r[$COL_GURU.STATUS] -ne "Aktif") { continue }
                $fd = [string]$r[$COL_GURU.FACE]
                if (-not [string]::IsNullOrWhiteSpace($fd)) {
                    [void]$items.Add(@{
                        kategori = "Guru"; id = [string]$r[$COL_GURU.ID]; nomorInduk = [string]$r[$COL_GURU.NIP]
                        nama = [string]$r[$COL_GURU.NAMA]; info = [string]$r[$COL_GURU.JABATAN]
                        barcode = [string]$r[$COL_GURU.BARCODE]; descriptor = $fd
                    })
                }
            }
            Send-Json $res @{ ok = $true; items = $items }
            return
        }

        if ($path -eq "/api/faces/register" -and $method -eq "POST") {
            $b = Read-RequestBody $req
            $kat = [string]$b["kategori"]
            $id = [string]$b["id"]
            $desc = [string]$b["faceDescriptor"]
            $foto = [string]$b["foto"]
            if ([string]::IsNullOrWhiteSpace($desc)) {
                Send-Json $res @{ ok = $false; message = "Data vektor wajah tidak boleh kosong." } 400; return
            }
            if ($kat -eq "Siswa") {
                $tSiswa = Read-Table "DataSiswa" $HEADERS_SISWA
                $ok = $false
                for ($i = 0; $i -lt $tSiswa.rows.Count; $i++) {
                    if ([string]$tSiswa.rows[$i][$COL_SISWA.ID] -eq $id) {
                        $tSiswa.rows[$i][$COL_SISWA.FACE] = $desc
                        if ($foto) { $tSiswa.rows[$i][$COL_SISWA.FOTO] = $foto }
                        $ok = $true; break
                    }
                }
                if (-not $ok) { Send-Json $res @{ ok = $false; message = "Siswa tidak ditemukan." } 404; return }
                Save-Table "DataSiswa" $tSiswa
                Send-Json $res @{ ok = $true }
                return
            } else {
                $tGuru = Read-Table "DataGuru" $HEADERS_GURU
                $ok = $false
                for ($i = 0; $i -lt $tGuru.rows.Count; $i++) {
                    if ([string]$tGuru.rows[$i][$COL_GURU.ID] -eq $id) {
                        $tGuru.rows[$i][$COL_GURU.FACE] = $desc
                        if ($foto) { $tGuru.rows[$i][$COL_GURU.FOTO] = $foto }
                        $ok = $true; break
                    }
                }
                if (-not $ok) { Send-Json $res @{ ok = $false; message = "Guru tidak ditemukan." } 404; return }
                Save-Table "DataGuru" $tGuru
                Send-Json $res @{ ok = $true }
                return
            }
        }

        # ---------------- ATTENDANCE ----------------
        if ($path -eq "/api/attendance" -and $method -eq "GET") {
            $tPres = Read-Table "LogPresensi" $HEADERS_PRESENSI
            $search = ([string]$q["search"]).Trim().ToLowerInvariant()
            $katF = [string]$q["kategori"]
            $kelasF = [string]$q["kelas"]
            $statusF = [string]$q["status"]
            $startD = [string]$q["startDate"]
            $endD = [string]$q["endDate"]
            $limit = if ($q["limit"]) { [int]$q["limit"] } else { 25 }
            $offset = if ($q["offset"]) { [int]$q["offset"] } else { 0 }

            $filtered = New-Object System.Collections.ArrayList
            for ($i = $tPres.rows.Count - 1; $i -ge 0; $i--) {
                $r = $tPres.rows[$i]
                $tgl = [string]$r[$COL_PRESENSI.TANGGAL]
                $kat = [string]$r[$COL_PRESENSI.KATEGORI]
                $kj = [string]$r[$COL_PRESENSI.KELAS_JABATAN]
                $st = [string]$r[$COL_PRESENSI.STATUS]
                if ($startD -and $tgl -lt $startD) { continue }
                if ($endD -and $tgl -gt $endD) { continue }
                if ($katF -and $katF -ne "Semua" -and $kat -ne $katF) { continue }
                if ($kelasF -and $kelasF -ne "Semua" -and $kj -ne $kelasF) { continue }
                if ($statusF -and $statusF -ne "Semua" -and $st -ne $statusF) { continue }
                if ($search) {
                    $hay = (([string]$r[$COL_PRESENSI.NAMA]) + " " + ([string]$r[$COL_PRESENSI.NOMOR_INDUK]) + " " + $kj + " " + ([string]$r[$COL_PRESENSI.ID])).ToLowerInvariant()
                    if (-not $hay.Contains($search)) { continue }
                }
                [void]$filtered.Add((Row-ToPresensi $r))
            }
            $total = $filtered.Count
            $paged = New-Object System.Collections.ArrayList
            $endIdx = [Math]::Min($offset + $limit, $total)
            for ($i = $offset; $i -lt $endIdx; $i++) { [void]$paged.Add($filtered[$i]) }
            Send-Json $res @{ ok = $true; items = $paged; total = $total; limit = $limit; offset = $offset }
            return
        }

        if ($path -eq "/api/attendance/scan" -and $method -eq "POST") {
            $b = Read-RequestBody $req
            $barcode = ([string]$b["barcode"]).Trim()
            $subjekId = ([string]$b["idSubjek"]).Trim()
            $metode = if ($b["metode"]) { [string]$b["metode"] } else { "Barcode" }
            $buktiFoto = [string]$b["buktiFoto"]
            $operator = if ($b["operator"]) { [string]$b["operator"] } else { "Kiosk" }
            $forceMode = [string]$b["forceMode"] # "" | "Masuk" | "Pulang"

            $tSiswa = Read-Table "DataSiswa" $HEADERS_SISWA
            $tGuru = Read-Table "DataGuru" $HEADERS_GURU
            $tPres = Read-Table "LogPresensi" $HEADERS_PRESENSI
            $tSet = Read-Table "PengaturanSekolah" $HEADERS_SETTING
            $sMap = Get-SettingsMap $tSet

            $kat = ""; $foundId = ""; $noInduk = ""; $nama = ""; $kelasJab = ""; $statusAktif = ""
            foreach ($r in $tSiswa.rows) {
                if (($subjekId -and [string]$r[$COL_SISWA.ID] -eq $subjekId) -or ($barcode -and ([string]$r[$COL_SISWA.BARCODE] -eq $barcode -or [string]$r[$COL_SISWA.NISN] -eq $barcode))) {
                    $kat = "Siswa"; $foundId = [string]$r[$COL_SISWA.ID]; $noInduk = [string]$r[$COL_SISWA.NISN]
                    $nama = [string]$r[$COL_SISWA.NAMA]; $kelasJab = [string]$r[$COL_SISWA.NAMA_KELAS]; $statusAktif = [string]$r[$COL_SISWA.STATUS]
                    break
                }
            }
            if (-not $foundId) {
                foreach ($r in $tGuru.rows) {
                    if (($subjekId -and [string]$r[$COL_GURU.ID] -eq $subjekId) -or ($barcode -and ([string]$r[$COL_GURU.BARCODE] -eq $barcode -or [string]$r[$COL_GURU.NIP] -eq $barcode))) {
                        $kat = "Guru"; $foundId = [string]$r[$COL_GURU.ID]; $noInduk = [string]$r[$COL_GURU.NIP]
                        $nama = [string]$r[$COL_GURU.NAMA]; $kelasJab = [string]$r[$COL_GURU.JABATAN]; $statusAktif = [string]$r[$COL_GURU.STATUS]
                        break
                    }
                }
            }

            if (-not $foundId) {
                Send-Json $res @{ ok = $false; code = "NOT_REGISTERED"; message = "Data tidak dikenali atau belum terdaftar di sistem SMPN 6 Bathin Solapan." } 404
                return
            }
            if ($statusAktif -ne "Aktif") {
                Send-Json $res @{ ok = $false; code = "INACTIVE"; message = "$nama berstatus '$statusAktif' dan tidak dapat melakukan presensi." } 403
                return
            }

            $nowDt = Get-Date
            $today = $nowDt.ToString("yyyy-MM-dd")
            $ymd = $nowDt.ToString("yyyyMMdd")
            $nowTime = $nowDt.ToString("HH:mm:ss")
            $nowMins = ($nowDt.Hour * 60) + $nowDt.Minute

            $batasPulangMins = Parse-Minutes $sMap["BatasMulaiPulang"]
            $isPulangSession = ($nowMins -ge $batasPulangMins)
            if ($forceMode -eq "Masuk") { $isPulangSession = $false }
            elseif ($forceMode -eq "Pulang") { $isPulangSession = $true }

            # Cek apakah sudah ada record hari ini
            $existingIdx = -1
            for ($i = 0; $i -lt $tPres.rows.Count; $i++) {
                if ([string]$tPres.rows[$i][$COL_PRESENSI.TANGGAL] -eq $today -and [string]$tPres.rows[$i][$COL_PRESENSI.ID_SUBJEK] -eq $foundId) {
                    $existingIdx = $i; break
                }
            }

            if ($existingIdx -ge 0) {
                $row = $tPres.rows[$existingIdx]
                $jamMasukOld = [string]$row[$COL_PRESENSI.JAM_MASUK]
                $jamPulangOld = [string]$row[$COL_PRESENSI.JAM_PULANG]

                # Cooldown 3 menit dari jam masuk
                if ($jamMasukOld -and $jamMasukOld -ne "-") {
                    $inDt = [DateTime]::ParseExact("$today $jamMasukOld", "yyyy-MM-dd HH:mm:ss", [System.Globalization.CultureInfo]::InvariantCulture)
                    $diffSec = ($nowDt - $inDt).TotalSeconds
                    if ($diffSec -lt 180 -and -not $forceMode) {
                        Send-Json $res @{
                            ok = $true; action = "COOLDOWN"
                            message = "$nama baru saja tercatat masuk pada $jamMasukOld."
                            record = (Row-ToPresensi $row)
                        }
                        return
                    }
                }

                if ($isPulangSession) {
                    if ($jamPulangOld -and $jamPulangOld -ne "-") {
                        Send-Json $res @{
                            ok = $true; action = "ALREADY_OUT"
                            message = "$nama sudah tercatat pulang pada $jamPulangOld."
                            record = (Row-ToPresensi $row)
                        }
                        return
                    }
                    $tPres.rows[$existingIdx][$COL_PRESENSI.JAM_PULANG] = $nowTime
                    $tPres.rows[$existingIdx][$COL_PRESENSI.METODE_PULANG] = $metode
                    if ($buktiFoto -and [string]::IsNullOrWhiteSpace([string]$tPres.rows[$existingIdx][$COL_PRESENSI.BUKTI_FOTO])) {
                        $tPres.rows[$existingIdx][$COL_PRESENSI.BUKTI_FOTO] = $buktiFoto
                    }
                    Save-Table "LogPresensi" $tPres
                    Send-Json $res @{
                        ok = $true; action = "CHECK_OUT"
                        message = "Presensi Pulang berhasil: $nama ($kelasJab) pukul $nowTime"
                        record = (Row-ToPresensi $tPres.rows[$existingIdx])
                    }
                    return
                } else {
                    Send-Json $res @{
                        ok = $true; action = "ALREADY_IN"
                        message = "$nama sudah tercatat masuk hari ini pukul $jamMasukOld ($($row[$COL_PRESENSI.STATUS]))."
                        record = (Row-ToPresensi $row)
                    }
                    return
                }
            }

            # Record baru hari ini
            $jamTargetStr = if ($kat -eq "Guru") { $sMap["JamMasukGuru"] } else { $sMap["JamMasukSiswa"] }
            $tolMenit = if ($kat -eq "Guru") { [int]$sMap["ToleransiGuruMenit"] } else { [int]$sMap["ToleransiSiswaMenit"] }
            $targetMins = Parse-Minutes $jamTargetStr

            $statusHadir = "Hadir"
            $menitTelat = 0
            $jamMasuk = $nowTime
            $jamPulang = "-"
            $metodeMasuk = $metode
            $metodePulang = "-"
            $ket = "Scan $metode tepat waktu"

            if ($isPulangSession) {
                $statusHadir = "Hadir"
                $jamMasuk = "-"
                $jamPulang = $nowTime
                $metodeMasuk = "-"
                $metodePulang = $metode
                $ket = "Scan pulang tanpa scan masuk pagi"
            } else {
                if ($nowMins -gt ($targetMins + $tolMenit)) {
                    $statusHadir = "Terlambat"
                    $menitTelat = $nowMins - $targetMins
                    $ket = "Terlambat $menitTelat menit (batas $jamTargetStr + $tolMenit mnt)"
                }
            }

            $newId = New-SequentialId "PRS" $ymd $tPres.rows $COL_PRESENSI.ID
            $newRow = Make-Row @($newId, $today, $kat, $foundId, $noInduk, $nama, $kelasJab, $jamMasuk, $jamPulang, $statusHadir, $menitTelat, $metodeMasuk, $metodePulang, $buktiFoto, $ket, $operator)
            [void]$tPres.rows.Add($newRow)
            Save-Table "LogPresensi" $tPres
            Send-Json $res @{
                ok = $true
                action = if ($isPulangSession) { "CHECK_OUT" } else { "CHECK_IN" }
                message = "Presensi berhasil: $nama ($kelasJab) - $statusHadir"
                record = (Row-ToPresensi $newRow)
            }
            return
        }

        if ($path -eq "/api/attendance/manual" -and $method -eq "POST") {
            $b = Read-RequestBody $req
            $tgl = if ($b["tanggal"]) { [string]$b["tanggal"] } else { (Get-Date).ToString("yyyy-MM-dd") }
            $kat = [string]$b["kategori"]
            $idSubjek = [string]$b["idSubjek"]
            $status = [string]$b["status"]
            $ket = [string]$b["keterangan"]
            $operator = if ($b["operator"]) { [string]$b["operator"] } else { "Guru Piket" }

            $noInduk = ""; $nama = ""; $kelasJab = ""
            if ($kat -eq "Siswa") {
                $tSiswa = Read-Table "DataSiswa" $HEADERS_SISWA
                foreach ($r in $tSiswa.rows) {
                    if ([string]$r[$COL_SISWA.ID] -eq $idSubjek) {
                        $noInduk = [string]$r[$COL_SISWA.NISN]; $nama = [string]$r[$COL_SISWA.NAMA]; $kelasJab = [string]$r[$COL_SISWA.NAMA_KELAS]; break
                    }
                }
            } else {
                $tGuru = Read-Table "DataGuru" $HEADERS_GURU
                foreach ($r in $tGuru.rows) {
                    if ([string]$r[$COL_GURU.ID] -eq $idSubjek) {
                        $noInduk = [string]$r[$COL_GURU.NIP]; $nama = [string]$r[$COL_GURU.NAMA]; $kelasJab = [string]$r[$COL_GURU.JABATAN]; break
                    }
                }
            }
            if (-not $nama) { Send-Json $res @{ ok = $false; message = "Subjek tidak ditemukan." } 404; return }

            $tPres = Read-Table "LogPresensi" $HEADERS_PRESENSI
            $existingIdx = -1
            for ($i = 0; $i -lt $tPres.rows.Count; $i++) {
                if ([string]$tPres.rows[$i][$COL_PRESENSI.TANGGAL] -eq $tgl -and [string]$tPres.rows[$i][$COL_PRESENSI.ID_SUBJEK] -eq $idSubjek) {
                    $existingIdx = $i; break
                }
            }
            if ($existingIdx -ge 0) {
                $tPres.rows[$existingIdx][$COL_PRESENSI.STATUS] = $status
                $tPres.rows[$existingIdx][$COL_PRESENSI.KETERANGAN] = $ket
                $tPres.rows[$existingIdx][$COL_PRESENSI.DICATAT_OLEH] = $operator
                if (@("Izin","Sakit","Alfa","Dispen") -contains $status) {
                    $tPres.rows[$existingIdx][$COL_PRESENSI.MENIT_TELAT] = 0
                }
                Save-Table "LogPresensi" $tPres
                Send-Json $res @{ ok = $true; record = (Row-ToPresensi $tPres.rows[$existingIdx]) }
                return
            } else {
                $ymd = $tgl -replace "-", ""
                $newId = New-SequentialId "PRS" $ymd $tPres.rows $COL_PRESENSI.ID
                $jm = if ($status -eq "Hadir") { (Get-Date).ToString("HH:mm:ss") } else { "-" }
                $newRow = Make-Row @($newId, $tgl, $kat, $idSubjek, $noInduk, $nama, $kelasJab, $jm, "-", $status, 0, "Manual", "-", "", $ket, $operator)
                [void]$tPres.rows.Add($newRow)
                Save-Table "LogPresensi" $tPres
                Send-Json $res @{ ok = $true; record = (Row-ToPresensi $newRow) }
                return
            }
        }

        if ($path -eq "/api/attendance/auto-alfa" -and $method -eq "POST") {
            $b = Read-RequestBody $req
            $tgl = if ($b["tanggal"]) { [string]$b["tanggal"] } else { (Get-Date).ToString("yyyy-MM-dd") }
            $operator = if ($b["operator"]) { [string]$b["operator"] } else { "Sistem Auto-Alfa" }
            $tSet = Read-Table "PengaturanSekolah" $HEADERS_SETTING
            $sMap = Get-SettingsMap $tSet
            $tLibur = Read-Table "JadwalLibur" $HEADERS_LIBUR
            if (-not (Is-SchoolDay $tgl $sMap $tLibur)) {
                Send-Json $res @{ ok = $false; message = "Tanggal $tgl adalah hari libur / akhir pekan sekolah." } 400; return
            }
            $tSiswa = Read-Table "DataSiswa" $HEADERS_SISWA
            $tGuru = Read-Table "DataGuru" $HEADERS_GURU
            $tPres = Read-Table "LogPresensi" $HEADERS_PRESENSI

            $presentIds = @{}
            foreach ($r in $tPres.rows) {
                if ([string]$r[$COL_PRESENSI.TANGGAL] -eq $tgl) {
                    $presentIds[[string]$r[$COL_PRESENSI.ID_SUBJEK]] = $true
                }
            }
            $ymd = $tgl -replace "-", ""
            $addedCount = 0
            foreach ($s in $tSiswa.rows) {
                if ([string]$s[$COL_SISWA.STATUS] -ne "Aktif") { continue }
                $sid = [string]$s[$COL_SISWA.ID]
                if (-not $presentIds.ContainsKey($sid)) {
                    $newId = New-SequentialId "PRS" $ymd $tPres.rows $COL_PRESENSI.ID
                    [void]$tPres.rows.Add((Make-Row @($newId, $tgl, "Siswa", $sid, [string]$s[$COL_SISWA.NISN], [string]$s[$COL_SISWA.NAMA], [string]$s[$COL_SISWA.NAMA_KELAS], "-", "-", "Alfa", 0, "Manual", "-", "", "Penutupan harian otomatis (tanpa keterangan)", $operator)))
                    $addedCount++
                }
            }
            foreach ($g in $tGuru.rows) {
                if ([string]$g[$COL_GURU.STATUS] -ne "Aktif") { continue }
                $gid = [string]$g[$COL_GURU.ID]
                if (-not $presentIds.ContainsKey($gid)) {
                    $newId = New-SequentialId "PRS" $ymd $tPres.rows $COL_PRESENSI.ID
                    [void]$tPres.rows.Add((Make-Row @($newId, $tgl, "Guru", $gid, [string]$g[$COL_GURU.NIP], [string]$g[$COL_GURU.NAMA], [string]$g[$COL_GURU.JABATAN], "-", "-", "Alfa", 0, "Manual", "-", "", "Penutupan harian otomatis (tanpa keterangan)", $operator)))
                    $addedCount++
                }
            }
            Save-Table "LogPresensi" $tPres
            Send-Json $res @{ ok = $true; addedCount = $addedCount; tanggal = $tgl }
            return
        }

        # ---------------- PROMOTIONS / KENAIKAN KELAS ----------------
        if ($path -eq "/api/promotions/apply" -and $method -eq "POST") {
            $b = Read-RequestBody $req
            $assignments = $b["assignments"] # array of { idSiswa, targetClass, graduate: bool }
            $operator = if ($b["operator"]) { [string]$b["operator"] } else { "Admin" }
            $tahunBaru = [string]$b["tahunAjaran"]

            $tSiswa = Read-Table "DataSiswa" $HEADERS_SISWA
            $tKelas = Read-Table "DataKelas" $HEADERS_KELAS
            $tMut = Read-Table "LogMutasi" $HEADERS_MUTASI
            $tSet = Read-Table "PengaturanSekolah" $HEADERS_SETTING
            $sMap = Get-SettingsMap $tSet
            $ta = if ($tahunBaru) { $tahunBaru } else { $sMap["TahunAjaran"] }
            $ym = (Get-Date).ToString("yyyyMM")
            $today = (Get-Date).ToString("yyyy-MM-dd")
            $processed = 0

            foreach ($a in $assignments) {
                $sid = [string]$a["idSiswa"]
                $tClass = ([string]$a["targetClass"]).Trim()
                $isGrad = [bool]$a["graduate"]

                for ($i = 0; $i -lt $tSiswa.rows.Count; $i++) {
                    if ([string]$tSiswa.rows[$i][$COL_SISWA.ID] -eq $sid) {
                        $oldK = [string]$tSiswa.rows[$i][$COL_SISWA.NAMA_KELAS]
                        $sNama = [string]$tSiswa.rows[$i][$COL_SISWA.NAMA]
                        if ($isGrad -or $tClass -eq "LULUS") {
                            $tSiswa.rows[$i][$COL_SISWA.STATUS] = "Lulus"
                            $mId = New-SequentialId "MUT" $ym $tMut.rows $COL_MUTASI.ID
                            [void]$tMut.rows.Add((Make-Row @($mId, $today, "Lulus", $sid, $sNama, $oldK, "Alumni / Lulus", "Kelulusan Tahun Ajaran $ta", $operator)))
                        } else {
                            $idKelas = ""
                            foreach ($kr in $tKelas.rows) {
                                if (([string]$kr[$COL_KELAS.NAMA]).ToUpperInvariant() -eq $tClass.ToUpperInvariant()) {
                                    $idKelas = [string]$kr[$COL_KELAS.ID]; $tClass = [string]$kr[$COL_KELAS.NAMA]; break
                                }
                            }
                            if (-not $idKelas) {
                                $idKelas = New-SequentialId "KLS" $ym $tKelas.rows $COL_KELAS.ID
                                $tingkat = ($tClass -replace "[^0-9]", "")
                                if ([string]::IsNullOrWhiteSpace($tingkat)) { $tingkat = "8" }
                                [void]$tKelas.rows.Add((Make-Row @($idKelas, $tClass, $tingkat, $ta, "-", 32, "Aktif")))
                            }
                            $tSiswa.rows[$i][$COL_SISWA.ID_KELAS] = $idKelas
                            $tSiswa.rows[$i][$COL_SISWA.NAMA_KELAS] = $tClass
                            $mId = New-SequentialId "MUT" $ym $tMut.rows $COL_MUTASI.ID
                            [void]$tMut.rows.Add((Make-Row @($mId, $today, "Kenaikan & Acak Kelas", $sid, $sNama, $oldK, $tClass, "Kenaikan kelas Tahun Ajaran $ta", $operator)))
                        }
                        $processed++
                        break
                    }
                }
            }
            Save-Table "DataKelas" $tKelas
            Save-Table "DataSiswa" $tSiswa
            Save-Table "LogMutasi" $tMut
            Send-Json $res @{ ok = $true; processed = $processed }
            return
        }

        # ---------------- MUTATIONS LOG ----------------
        if ($path -eq "/api/mutations" -and $method -eq "GET") {
            $tMut = Read-Table "LogMutasi" $HEADERS_MUTASI
            $search = ([string]$q["search"]).Trim().ToLowerInvariant()
            $jenisF = [string]$q["jenis"]
            $limit = if ($q["limit"]) { [int]$q["limit"] } else { 25 }
            $offset = if ($q["offset"]) { [int]$q["offset"] } else { 0 }

            $filtered = New-Object System.Collections.ArrayList
            for ($i = $tMut.rows.Count - 1; $i -ge 0; $i--) {
                $r = $tMut.rows[$i]
                $jn = [string]$r[$COL_MUTASI.JENIS]
                if ($jenisF -and $jenisF -ne "Semua" -and $jn -ne $jenisF) { continue }
                if ($search) {
                    $hay = (([string]$r[$COL_MUTASI.NAMA_SISWA]) + " " + ([string]$r[$COL_MUTASI.KELAS_ASAL]) + " " + ([string]$r[$COL_MUTASI.KELAS_TUJUAN]) + " " + $jn).ToLowerInvariant()
                    if (-not $hay.Contains($search)) { continue }
                }
                [void]$filtered.Add((Row-ToMutasi $r))
            }
            $total = $filtered.Count
            $paged = New-Object System.Collections.ArrayList
            $endIdx = [Math]::Min($offset + $limit, $total)
            for ($i = $offset; $i -lt $endIdx; $i++) { [void]$paged.Add($filtered[$i]) }
            Send-Json $res @{ ok = $true; items = $paged; total = $total; limit = $limit; offset = $offset }
            return
        }

        # ---------------- REPORTS (7 LAPORAN LENGKAP) ----------------
        if ($path -eq "/api/reports" -and $method -eq "GET") {
            $type = if ($q["type"]) { [string]$q["type"] } else { "daily" }
            $katF = if ($q["kategori"]) { [string]$q["kategori"] } else { "Siswa" }
            $kelasF = if ($q["kelas"]) { [string]$q["kelas"] } else { "Semua" }
            $statusF = if ($q["status"]) { [string]$q["status"] } else { "Semua" }
            $dateStr = if ($q["date"]) { [string]$q["date"] } else { (Get-Date).ToString("yyyy-MM-dd") }
            $monthStr = if ($q["month"]) { [string]$q["month"] } else { (Get-Date).ToString("yyyy-MM") }
            $startD = if ($q["startDate"]) { [string]$q["startDate"] } else { (Get-Date).ToString("yyyy-MM-01") }
            $endD = if ($q["endDate"]) { [string]$q["endDate"] } else { (Get-Date).ToString("yyyy-MM-dd") }

            $tSiswa = Read-Table "DataSiswa" $HEADERS_SISWA
            $tGuru = Read-Table "DataGuru" $HEADERS_GURU
            $tKelas = Read-Table "DataKelas" $HEADERS_KELAS
            $tPres = Read-Table "LogPresensi" $HEADERS_PRESENSI
            $tSet = Read-Table "PengaturanSekolah" $HEADERS_SETTING
            $tLibur = Read-Table "JadwalLibur" $HEADERS_LIBUR
            $sMap = Get-SettingsMap $tSet

            if ($type -eq "daily") {
                $items = New-Object System.Collections.ArrayList
                foreach ($r in $tPres.rows) {
                    if ([string]$r[$COL_PRESENSI.TANGGAL] -ne $dateStr) { continue }
                    if ($katF -ne "Semua" -and [string]$r[$COL_PRESENSI.KATEGORI] -ne $katF) { continue }
                    if ($kelasF -ne "Semua" -and [string]$r[$COL_PRESENSI.KELAS_JABATAN] -ne $kelasF) { continue }
                    if ($statusF -ne "Semua" -and [string]$r[$COL_PRESENSI.STATUS] -ne $statusF) { continue }
                    [void]$items.Add((Row-ToPresensi $r))
                }
                Send-Json $res @{ ok = $true; type = "daily"; date = $dateStr; items = $items }
                return
            }

            if ($type -eq "monthly") {
                $parts = $monthStr.Split("-")
                $yr = [int]$parts[0]; $mo = [int]$parts[1]
                $daysInMonth = [DateTime]::DaysInMonth($yr, $mo)

                # Index presensi bulan berjalan: key = "idSubjek|day"
                $logMap = @{}
                foreach ($r in $tPres.rows) {
                    $t = [string]$r[$COL_PRESENSI.TANGGAL]
                    if ($t.StartsWith($monthStr)) {
                        $d = [int]$t.Substring(8, 2)
                        $k = ([string]$r[$COL_PRESENSI.ID_SUBJEK]) + "|" + $d
                        $logMap[$k] = [string]$r[$COL_PRESENSI.STATUS]
                    }
                }

                $dayStatus = New-Object System.Collections.ArrayList
                $effectiveDays = 0
                for ($d = 1; $d -le $daysInMonth; $d++) {
                    $dFull = "{0:D4}-{1:D2}-{2:D2}" -f $yr, $mo, $d
                    $isEff = Is-SchoolDay $dFull $sMap $tLibur
                    if ($isEff) { $effectiveDays++ }
                    [void]$dayStatus.Add(@{ day = $d; date = $dFull; effective = $isEff })
                }

                $subjects = New-Object System.Collections.ArrayList
                if ($katF -eq "Guru") {
                    foreach ($g in $tGuru.rows) {
                        if ([string]$g[$COL_GURU.STATUS] -ne "Aktif") { continue }
                        [void]$subjects.Add(@{ id = [string]$g[$COL_GURU.ID]; nomorInduk = [string]$g[$COL_GURU.NIP]; nama = [string]$g[$COL_GURU.NAMA]; kelas = [string]$g[$COL_GURU.JABATAN] })
                    }
                } else {
                    foreach ($s in $tSiswa.rows) {
                        if ([string]$s[$COL_SISWA.STATUS] -ne "Aktif") { continue }
                        if ($kelasF -ne "Semua" -and [string]$s[$COL_SISWA.NAMA_KELAS] -ne $kelasF) { continue }
                        [void]$subjects.Add(@{ id = [string]$s[$COL_SISWA.ID]; nomorInduk = [string]$s[$COL_SISWA.NISN]; nama = [string]$s[$COL_SISWA.NAMA]; kelas = [string]$s[$COL_SISWA.NAMA_KELAS] })
                    }
                }

                $matrix = New-Object System.Collections.ArrayList
                foreach ($sub in $subjects) {
                    $daysArr = New-Object System.Collections.ArrayList
                    $cH = 0; $cT = 0; $cI = 0; $cS = 0; $cD = 0; $cA = 0
                    for ($d = 1; $d -le $daysInMonth; $d++) {
                        $key = $sub.id + "|" + $d
                        $code = ""
                        if ($logMap.ContainsKey($key)) {
                            $st = $logMap[$key]
                            switch ($st) {
                                "Hadir"     { $code = "H"; $cH++ }
                                "Terlambat" { $code = "T"; $cT++ }
                                "Izin"      { $code = "I"; $cI++ }
                                "Sakit"     { $code = "S"; $cS++ }
                                "Dispen"    { $code = "D"; $cD++ }
                                "Alfa"      { $code = "A"; $cA++ }
                                default     { $code = "-" }
                            }
                        } else {
                            if (-not $dayStatus[$d - 1].effective) { $code = "L" } else { $code = "." }
                        }
                        [void]$daysArr.Add($code)
                    }
                    $hadirTotal = $cH + $cT + $cD
                    $denom = $cH + $cT + $cI + $cS + $cD + $cA
                    $pct = if ($denom -gt 0) { [Math]::Round(($hadirTotal / $denom) * 100, 1) } else { 0 }
                    [void]$matrix.Add(@{
                        id = $sub.id; nomorInduk = $sub.nomorInduk; nama = $sub.nama; kelas = $sub.kelas
                        days = $daysArr; h = $cH; t = $cT; i = $cI; s = $cS; d = $cD; a = $cA; pct = $pct
                    })
                }
                Send-Json $res @{ ok = $true; type = "monthly"; month = $monthStr; daysInMonth = $daysInMonth; effectiveDays = $effectiveDays; dayStatus = $dayStatus; items = $matrix }
                return
            }

            if ($type -eq "range" -or $type -eq "late" -or $type -eq "teacher") {
                $targetKat = if ($type -eq "teacher") { "Guru" } else { $katF }
                $agg = @{}
                $subjects = New-Object System.Collections.ArrayList
                if ($targetKat -eq "Guru" -or $targetKat -eq "Semua") {
                    foreach ($g in $tGuru.rows) {
                        if ([string]$g[$COL_GURU.STATUS] -ne "Aktif") { continue }
                        $id = [string]$g[$COL_GURU.ID]
                        $obj = @{ id = $id; kategori = "Guru"; nomorInduk = [string]$g[$COL_GURU.NIP]; nama = [string]$g[$COL_GURU.NAMA]; kelas = [string]$g[$COL_GURU.JABATAN]; h = 0; t = 0; i = 0; s = 0; d = 0; a = 0; menitTelat = 0 }
                        $agg[$id] = $obj; [void]$subjects.Add($obj)
                    }
                }
                if ($targetKat -eq "Siswa" -or $targetKat -eq "Semua") {
                    foreach ($s in $tSiswa.rows) {
                        if ([string]$s[$COL_SISWA.STATUS] -ne "Aktif") { continue }
                        if ($kelasF -ne "Semua" -and [string]$s[$COL_SISWA.NAMA_KELAS] -ne $kelasF) { continue }
                        $id = [string]$s[$COL_SISWA.ID]
                        $obj = @{ id = $id; kategori = "Siswa"; nomorInduk = [string]$s[$COL_SISWA.NISN]; nama = [string]$s[$COL_SISWA.NAMA]; kelas = [string]$s[$COL_SISWA.NAMA_KELAS]; h = 0; t = 0; i = 0; s = 0; d = 0; a = 0; menitTelat = 0 }
                        $agg[$id] = $obj; [void]$subjects.Add($obj)
                    }
                }

                foreach ($r in $tPres.rows) {
                    $tgl = [string]$r[$COL_PRESENSI.TANGGAL]
                    if ($tgl -lt $startD -or $tgl -gt $endD) { continue }
                    $sid = [string]$r[$COL_PRESENSI.ID_SUBJEK]
                    if (-not $agg.ContainsKey($sid)) { continue }
                    $st = [string]$r[$COL_PRESENSI.STATUS]
                    switch ($st) {
                        "Hadir"     { $agg[$sid].h++ }
                        "Terlambat" { $agg[$sid].t++; $agg[$sid].menitTelat += [int]$r[$COL_PRESENSI.MENIT_TELAT] }
                        "Izin"      { $agg[$sid].i++ }
                        "Sakit"     { $agg[$sid].s++ }
                        "Dispen"    { $agg[$sid].d++ }
                        "Alfa"      { $agg[$sid].a++ }
                    }
                }

                $outList = New-Object System.Collections.ArrayList
                foreach ($item in $subjects) {
                    $totalRec = $item.h + $item.t + $item.i + $item.s + $item.d + $item.a
                    $hadirTot = $item.h + $item.t + $item.d
                    $item["totalTercatat"] = $totalRec
                    $item["pct"] = if ($totalRec -gt 0) { [Math]::Round(($hadirTot / $totalRec) * 100, 1) } else { 0 }
                    if ($type -eq "late") {
                        if ($item.t -gt 0 -or $item.a -gt 0) { [void]$outList.Add($item) }
                    } else {
                        [void]$outList.Add($item)
                    }
                }
                if ($type -eq "late") {
                    $sortedLate = New-Object System.Collections.ArrayList
                    foreach ($x in ($outList | Sort-Object -Property @{Expression = { $_.a * 100 + $_.t * 10 + $_.menitTelat }; Descending = $true})) {
                        [void]$sortedLate.Add($x)
                    }
                    $outList = $sortedLate
                }
                Send-Json $res @{ ok = $true; type = $type; startDate = $startD; endDate = $endD; items = $outList }
                return
            }

            if ($type -eq "class_summary") {
                $outList = New-Object System.Collections.ArrayList
                foreach ($k in $tKelas.rows) {
                    if ([string]$k[$COL_KELAS.STATUS] -ne "Aktif") { continue }
                    $kName = [string]$k[$COL_KELAS.NAMA]
                    $kSiswa = @($tSiswa.rows | Where-Object { [string]$_[$COL_SISWA.NAMA_KELAS] -eq $kName -and [string]$_[$COL_SISWA.STATUS] -eq "Aktif" })
                    $idSet = @{}
                    foreach ($ks in $kSiswa) { $idSet[[string]$ks[$COL_SISWA.ID]] = $true }
                    $cH = 0; $cT = 0; $cI = 0; $cS = 0; $cD = 0; $cA = 0
                    foreach ($r in $tPres.rows) {
                        $tgl = [string]$r[$COL_PRESENSI.TANGGAL]
                        if ($tgl -lt $startD -or $tgl -gt $endD) { continue }
                        if (-not $idSet.ContainsKey([string]$r[$COL_PRESENSI.ID_SUBJEK])) { continue }
                        switch ([string]$r[$COL_PRESENSI.STATUS]) {
                            "Hadir"     { $cH++ }
                            "Terlambat" { $cT++ }
                            "Izin"      { $cI++ }
                            "Sakit"     { $cS++ }
                            "Dispen"    { $cD++ }
                            "Alfa"      { $cA++ }
                        }
                    }
                    $tot = $cH + $cT + $cI + $cS + $cD + $cA
                    $pct = if ($tot -gt 0) { [Math]::Round((($cH + $cT + $cD) / $tot) * 100, 1) } else { 0 }
                    [void]$outList.Add(@{
                        kelas = $kName; tingkat = [string]$k[$COL_KELAS.TINGKAT]; waliKelas = [string]$k[$COL_KELAS.WALI_KELAS]
                        jumlahSiswa = $kSiswa.Count; h = $cH; t = $cT; i = $cI; s = $cS; d = $cD; a = $cA; pct = $pct
                    })
                }
                Send-Json $res @{ ok = $true; type = "class_summary"; startDate = $startD; endDate = $endD; items = $outList }
                return
            }

            if ($type -eq "missing") {
                # Audit celah: Belum scan tanggal target, belum scan pulang, belum daftar wajah
                $logById = @{}
                foreach ($r in $tPres.rows) {
                    if ([string]$r[$COL_PRESENSI.TANGGAL] -eq $dateStr) {
                        $logById[[string]$r[$COL_PRESENSI.ID_SUBJEK]] = $r
                    }
                }
                $outList = New-Object System.Collections.ArrayList
                foreach ($s in $tSiswa.rows) {
                    if ([string]$s[$COL_SISWA.STATUS] -ne "Aktif") { continue }
                    if ($kelasF -ne "Semua" -and [string]$s[$COL_SISWA.NAMA_KELAS] -ne $kelasF) { continue }
                    $sid = [string]$s[$COL_SISWA.ID]
                    $hasFace = -not [string]::IsNullOrWhiteSpace([string]$s[$COL_SISWA.FACE])
                    $rec = $logById[$sid]
                    $masalah = New-Object System.Collections.ArrayList
                    if (-not $rec) { [void]$masalah.Add("Belum Scan Hari Ini") }
                    elseif ([string]$rec[$COL_PRESENSI.JAM_MASUK] -ne "-" -and [string]$rec[$COL_PRESENSI.JAM_PULANG] -eq "-") { [void]$masalah.Add("Belum Scan Pulang") }
                    if (-not $hasFace) { [void]$masalah.Add("Belum Daftar Wajah") }
                    if ($masalah.Count -gt 0) {
                        [void]$outList.Add(@{
                            kategori = "Siswa"; id = $sid; nomorInduk = [string]$s[$COL_SISWA.NISN]
                            nama = [string]$s[$COL_SISWA.NAMA]; kelas = [string]$s[$COL_SISWA.NAMA_KELAS]
                            hasFace = $hasFace; statusHariIni = if ($rec) { [string]$rec[$COL_PRESENSI.STATUS] } else { "Belum Ada" }
                            temuan = ($masalah -join ", ")
                        })
                    }
                }
                foreach ($g in $tGuru.rows) {
                    if ([string]$g[$COL_GURU.STATUS] -ne "Aktif") { continue }
                    if ($katF -eq "Siswa") { continue }
                    $gid = [string]$g[$COL_GURU.ID]
                    $hasFace = -not [string]::IsNullOrWhiteSpace([string]$g[$COL_GURU.FACE])
                    $rec = $logById[$gid]
                    $masalah = New-Object System.Collections.ArrayList
                    if (-not $rec) { [void]$masalah.Add("Belum Scan Hari Ini") }
                    elseif ([string]$rec[$COL_PRESENSI.JAM_MASUK] -ne "-" -and [string]$rec[$COL_PRESENSI.JAM_PULANG] -eq "-") { [void]$masalah.Add("Belum Scan Pulang") }
                    if (-not $hasFace) { [void]$masalah.Add("Belum Daftar Wajah") }
                    if ($masalah.Count -gt 0) {
                        [void]$outList.Add(@{
                            kategori = "Guru"; id = $gid; nomorInduk = [string]$g[$COL_GURU.NIP]
                            nama = [string]$g[$COL_GURU.NAMA]; kelas = [string]$g[$COL_GURU.JABATAN]
                            hasFace = $hasFace; statusHariIni = if ($rec) { [string]$rec[$COL_PRESENSI.STATUS] } else { "Belum Ada" }
                            temuan = ($masalah -join ", ")
                        })
                    }
                }
                Send-Json $res @{ ok = $true; type = "missing"; date = $dateStr; items = $outList }
                return
            }
        }

        # ---------------- SETTINGS & HOLIDAYS & USERS ----------------
        if ($path -eq "/api/settings") {
            $tSet = Read-Table "PengaturanSekolah" $HEADERS_SETTING
            if ($method -eq "GET") {
                Send-Json $res @{ ok = $true; settings = (Get-SettingsMap $tSet) }
                return
            }
            if ($method -eq "POST") {
                $b = Read-RequestBody $req
                foreach ($key in $b.Keys) {
                    $found = $false
                    for ($i = 0; $i -lt $tSet.rows.Count; $i++) {
                        if ([string]$tSet.rows[$i][$COL_SETTING.KUNCI] -eq $key) {
                            $tSet.rows[$i][$COL_SETTING.NILAI] = [string]$b[$key]
                            $found = $true; break
                        }
                    }
                    if (-not $found) {
                        [void]$tSet.rows.Add((Make-Row @([string]$key, [string]$b[$key])))
                    }
                }
                Save-Table "PengaturanSekolah" $tSet
                Send-Json $res @{ ok = $true; settings = (Get-SettingsMap $tSet) }
                return
            }
        }

        if ($path -eq "/api/holidays") {
            $tLibur = Read-Table "JadwalLibur" $HEADERS_LIBUR
            if ($method -eq "GET") {
                $list = New-Object System.Collections.ArrayList
                foreach ($r in $tLibur.rows) {
                    [void]$list.Add(@{ id = [string]$r[$COL_LIBUR.ID]; tanggal = [string]$r[$COL_LIBUR.TANGGAL]; keterangan = [string]$r[$COL_LIBUR.KETERANGAN]; jenis = [string]$r[$COL_LIBUR.JENIS] })
                }
                Send-Json $res @{ ok = $true; items = $list }
                return
            }
            if ($method -eq "POST") {
                $b = Read-RequestBody $req
                $ym = (Get-Date).ToString("yyyyMM")
                $newId = New-SequentialId "LBR" $ym $tLibur.rows $COL_LIBUR.ID
                [void]$tLibur.rows.Add((Make-Row @($newId, [string]$b["tanggal"], [string]$b["keterangan"], [string]$b["jenis"])))
                Save-Table "JadwalLibur" $tLibur
                Send-Json $res @{ ok = $true }
                return
            }
            if ($method -eq "DELETE") {
                $id = [string]$q["id"]
                $newRows = New-Object System.Collections.ArrayList
                foreach ($r in $tLibur.rows) { if ([string]$r[$COL_LIBUR.ID] -ne $id) { [void]$newRows.Add($r) } }
                $tLibur.rows = $newRows
                Save-Table "JadwalLibur" $tLibur
                Send-Json $res @{ ok = $true }
                return
            }
        }

        if ($path -eq "/api/users") {
            $tAkun = Read-Table "AkunPengguna" $HEADERS_AKUN
            if ($method -eq "GET") {
                $list = New-Object System.Collections.ArrayList
                foreach ($r in $tAkun.rows) {
                    [void]$list.Add(@{
                        id = [string]$r[$COL_AKUN.ID]; username = [string]$r[$COL_AKUN.USERNAME]
                        namaTampil = [string]$r[$COL_AKUN.NAMA_TAMPIL]; peran = [string]$r[$COL_AKUN.PERAN]
                        kelasBinaan = [string]$r[$COL_AKUN.KELAS_BINAAN]; status = [string]$r[$COL_AKUN.STATUS]
                    })
                }
                Send-Json $res @{ ok = $true; items = $list }
                return
            }
            if ($method -eq "POST") {
                $b = Read-RequestBody $req
                $u = ([string]$b["username"]).Trim()
                $p = [string]$b["password"]
                if ([string]::IsNullOrWhiteSpace($u)) { Send-Json $res @{ ok = $false; message = "Username wajib diisi." } 400; return }
                if ($b["id"]) {
                    for ($i = 0; $i -lt $tAkun.rows.Count; $i++) {
                        if ([string]$tAkun.rows[$i][$COL_AKUN.ID] -eq [string]$b["id"]) {
                            $tAkun.rows[$i][$COL_AKUN.USERNAME] = $u
                            if ($p) { $tAkun.rows[$i][$COL_AKUN.PASSWORD_HASH] = Get-Sha256Hash $p }
                            $tAkun.rows[$i][$COL_AKUN.NAMA_TAMPIL] = [string]$b["namaTampil"]
                            $tAkun.rows[$i][$COL_AKUN.PERAN] = [string]$b["peran"]
                            $tAkun.rows[$i][$COL_AKUN.KELAS_BINAAN] = [string]$b["kelasBinaan"]
                            $tAkun.rows[$i][$COL_AKUN.STATUS] = [string]$b["status"]
                            break
                        }
                    }
                } else {
                    if ([string]::IsNullOrWhiteSpace($p)) { Send-Json $res @{ ok = $false; message = "Password wajib diisi untuk akun baru." } 400; return }
                    foreach ($r in $tAkun.rows) {
                        if ([string]$r[$COL_AKUN.USERNAME] -eq $u) { Send-Json $res @{ ok = $false; message = "Username sudah dipakai." } 400; return }
                    }
                    $ym = (Get-Date).ToString("yyyyMM")
                    $newId = New-SequentialId "USR" $ym $tAkun.rows $COL_AKUN.ID
                    [void]$tAkun.rows.Add((Make-Row @($newId, $u, (Get-Sha256Hash $p), [string]$b["namaTampil"], [string]$b["peran"], [string]$b["kelasBinaan"], "Aktif")))
                }
                Save-Table "AkunPengguna" $tAkun
                Send-Json $res @{ ok = $true }
                return
            }
            if ($method -eq "DELETE") {
                $id = [string]$q["id"]
                if ($id -eq "USR-202607-001") { Send-Json $res @{ ok = $false; message = "Admin utama tidak boleh dihapus." } 400; return }
                $newRows = New-Object System.Collections.ArrayList
                foreach ($r in $tAkun.rows) { if ([string]$r[$COL_AKUN.ID] -ne $id) { [void]$newRows.Add($r) } }
                $tAkun.rows = $newRows
                Save-Table "AkunPengguna" $tAkun
                Send-Json $res @{ ok = $true }
                return
            }
        }

        if ($path -eq "/api/backup" -and $method -eq "GET") {
            $bundle = @{
                DataKelas = Read-Table "DataKelas" $HEADERS_KELAS
                DataSiswa = Read-Table "DataSiswa" $HEADERS_SISWA
                DataGuru = Read-Table "DataGuru" $HEADERS_GURU
                LogPresensi = Read-Table "LogPresensi" $HEADERS_PRESENSI
                LogMutasi = Read-Table "LogMutasi" $HEADERS_MUTASI
                JadwalLibur = Read-Table "JadwalLibur" $HEADERS_LIBUR
                PengaturanSekolah = Read-Table "PengaturanSekolah" $HEADERS_SETTING
                AkunPengguna = Read-Table "AkunPengguna" $HEADERS_AKUN
            }
            Send-Json $res @{ ok = $true; exportedAt = (Get-Date).ToString("o"); database = $bundle }
            return
        }

        Send-Json $res @{ ok = $false; message = "Endpoint tidak ditemukan: $path" } 404
    }
    catch {
        Send-Json $res @{ ok = $false; message = $_.Exception.Message } 500
    }
    finally {
        [System.Threading.Monitor]::Exit($script:DbLock)
    }
}

# ==============================================================================
# MAIN TCP HTTP LISTENER LOOP
# ==============================================================================
Initialize-Database

$listener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, $Port)
$listener.Start()
$prefix = "http://127.0.0.1:$Port/"

Write-Host "[OK] Database siap di: $script:DbDir" -ForegroundColor Green
Write-Host "[OK] Server berjalan di: $prefix" -ForegroundColor Cyan
Write-Host "Tekan Ctrl+C untuk menghentikan server." -ForegroundColor Yellow

try {
    while ($true) {
        $client = $listener.AcceptTcpClient()
        try {
            $stream = $client.GetStream()
            $stream.ReadTimeout = 10000
            $req = Parse-HttpRequest $stream
            if ($req) {
                $res = @{ Stream = $stream }
                $context = @{ Request = $req; Response = $res }
                $urlPath = $req.Url.AbsolutePath
                if ($urlPath.StartsWith("/api/")) {
                    Handle-Api $context
                } else {
                    Serve-StaticFile $res $urlPath
                }
            }
        } catch {
            try {
                $errBytes = [System.Text.Encoding]::UTF8.GetBytes('{"ok":false,"message":"Internal Server Error"}')
                Send-RawHttp @{ Stream = $client.GetStream() } 500 "application/json; charset=utf-8" $errBytes
            } catch {}
        } finally {
            try { $client.Close() } catch {}
        }
    }
} finally {
    $listener.Stop()
}
