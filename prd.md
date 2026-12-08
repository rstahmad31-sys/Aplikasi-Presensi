# PRD — Sistem Informasi Presensi SMPN 6 Bathin Solapan

---
## ZONA ATAS: SPESIFIKASI KEBUTUHAN PRODUK (BLUEPRINT AWAL)
---

### 1. Nama Projek & Problem Statement
- **Nama Projek:** Sistem Informasi Presensi Digital SMPN 6 Bathin Solapan
- **Latar Belakang Masalah:**
  Pencatatan kehadiran Guru dan Siswa di sekolah sering terkendala oleh antrean panjang saat jam masuk, risiko titip absen, proses rekap laporan harian/bulanan yang memakan waktu dan rawan selisih data, serta kerepotan operator TU setiap awal tahun ajaran ketika harus menginput ulang data per kelas dan mengacak pembagian rombel saat kenaikan kelas.
- **Solusi yang Dibangun:**
  Web App presensi responsif (HP & Laptop/PC) bergaya *Clean Modern SaaS* (mengadopsi estetika visual Airtable: latar gradasi biru langit lembut, topbar putih bersih, tombol biru solid & outline, panel kartu putih berbayangan halus dengan aksen sidebar indigo gelap, grafik donat/batang, dan tabel data rapi) yang menggabungkan **Scan Wajah (Face Recognition)** dan **Scan Barcode/QR**, dilengkapi sistem manajemen kelas/mutasi upload Excel per kelas, alat acak/distribusi kenaikan kelas, cetak kartu ID otomatis, serta laporan anti-celah siap ekspor Excel & PDF berkop resmi sekolah.

---

### 2. Peran Pengguna & Hak Akses
1. **Admin / Operator TU (Akses Penuh):**
   - Mengelola Master Data Kelas, Data Siswa, Data Guru & Staf.
   - Melakukan registrasi wajah & generate Barcode/QR otomatis.
   - Melakukan Upload Data Massal (CSV/Excel) per kelas, mutasi masuk/keluar, dan **Proses Kenaikan Kelas & Acak Rombel**.
   - Mengatur jadwal jam masuk/pulang, batas toleransi keterlambatan, hari libur nasional/sekolah, dan identitas Kop Sekolah.
   - Mengakses seluruh jenis laporan lengkap (Siswa & Guru) dan mengekspor ke Excel / PDF Cetak.
2. **Guru Piket / Wali Kelas (Akses Operasional & Kelas):**
   - Menjalankan layar scan presensi harian.
   - Menginput status **Sakit / Izin / Dispen / Tugas Luar** beserta keterangan dan lampiran catatan.
   - Memantau ringkasan kehadiran harian dan mencetak rekap kelas yang diampu.
   - *Catatan:* Tidak dapat menghapus master data, mengacak kenaikan kelas, atau mengubah pengaturan sistem inti.
3. **Mode Kiosk Scan Terkunci (Layar Gerbang / Piket):**
   - Tampilan fokus layar penuh untuk **Scan Wajah & Scan Barcode/QR** tanpa akses ke menu admin/pengaturan.
   - Dilengkapi **PIN Keluar Mode Kiosk** agar siswa tidak dapat mengutak-atik data di layar piket.

---

### 3. Arsitektur & Lingkungan Kerja
- **Pendekatan Arsitektur:** **Modular Web App + Local Backend Server Zero-Install**
  *(Dirancang khusus agar langsung berjalan maksimal di Windows sekolah tanpa perlu install Node.js, Python, atau database rumit, sekaligus kompatibel untuk di-hosting online).*
- **Komponen Teknis:**
  - **Launcher & Backend Server Lokal (`server.ps1` & `Jalankan-Aplikasi.bat`):** Memanfaatkan `System.Net.HttpListener` bawaan Windows PowerShell untuk menjalankan aplikasi di `http://localhost:8765` (Secure Context agar **Kamera Live `getUserMedia` diizinkan 100% oleh Chrome/Edge**), sekaligus menyediakan REST API backend untuk Search, Filter, Pagination (`limit` & `offset`), penguncian transaksi (Mutex), penomoran ID sekuensial otomatis, dan penyimpanan data persisten ke folder `database/*.json`.
  - **Frontend Modular (`index.html`, `styles.css`, `app.js`, serta modul fitur `scanner.js`, `reports.js`, `promotion.js`, `idcard.js`):**
    - HTML5 + CSS3 Modern (desain Anti-AI, responsif mobile-first & desktop grid, ikon SVG vektor tajam).
    - **Face Recognition:** `face-api.js` (ekstraksi descriptor wajah 128-dimensi & pencocokan real-time dengan overlay kotak deteksi wajah di kanvas kamera).
    - **Barcode & QR Scanner:** `html5-qrcode` + dukungan *USB Barcode Scanner* (keyboard input cepat) agar kartu pelajar/guru maupun barcode 1D/QR langsung terbaca instan.
    - **Barcode/QR Generator:** SVG/Canvas generator bawaan (Code128 & QR Code) untuk cetak Kartu Pelajar & ID Card Guru secara offline/online.
    - **Import/Export Excel:** `SheetJS (xlsx)` untuk baca/tulis file `.xlsx`/`.csv` + fallback CSV murni.
    - **Client-Side In-Memory Caching:** Data menu tersimpan di cache memori browser agar pindah menu instan (0 detik) dengan tombol `Refresh Data`.
    - **Fallback Mode Offline/Static:** Jika dibuka tanpa server lokal, tersedia *adapter* penyimpanan browser (`IndexedDB`) sehingga antarmuka tetap fungsional, dan data bisa di-export/import JSON kapan saja.

---

### 4. Alur Kerja Aplikasi (User Flow)
1. **Login & Pemilihan Mode:**
   - Buka aplikasi → Pengguna melihat Landing/Login Ringkas bergaya SaaS → Masuk sebagai **Admin/Operator**, **Guru Piket/Wali Kelas**, atau langsung klik **Mode Kiosk Scan** (butuh PIN saat ingin keluar kembali ke Admin).
2. **Registrasi Data Guru, Siswa & Wajah/Barcode:**
   - Operator menambah data satuan atau **Upload File Excel/CSV per Kelas** (misal upload langsung untuk Kelas 7A).
   - Sistem otomatis membuatkan **ID Unik & Kode Barcode/QR** sesuai kelasnya untuk setiap siswa/guru yang terdaftar.
   - Operator/Petugas melakukan **Registrasi Wajah** (arahkan wajah ke kamera selama 1–3 detik atau unggah foto wajah jelas menghadap depan) → sistem menyimpan profil vektor wajah ke database.
3. **Alur Presensi Harian (Scan Wajah & Barcode):**
   - Petugas/Pengguna memilih tab **Scan Wajah** atau **Scan Barcode/QR** (atau mode otomatis deteksi).
   - **Validasi Pendaftaran & Kelas:** Sistem mencocokkan wajah/barcode hanya terhadap daftar **Guru & Siswa Aktif yang sudah teregistrasi** (siswa nonaktif/lulus/keluar otomatis ditolak dengan peringatan jelas).
   - **Logika Masuk & Pulang Otomatis:**
     - Scan dalam rentang jam masuk → tercatat **Hadir** (jika ≤ batas toleransi) atau **Terlambat (X menit)** (jika > batas toleransi).
     - Scan dalam rentang jam pulang → melengkapi kolom **Jam Pulang** pada baris presensi hari yang sama (anti-dobel scan dalam jeda waktu singkat, misal cooldown 3 menit).
   - Foto bukti jepretan kamera saat scan + stempel waktu tersimpan otomatis sebagai bukti sah anti-titip absen.
   - Feedback suara *beep/notif* + kartu hasil scan (Nama, Status Guru/Siswa, Kelas, Jam, Status Hadir/Terlambat).
4. **Input Izin / Sakit / Dispen & Rekonsiliasi Alfa:**
   - Guru Piket / Wali Kelas membuka menu **Input Izin & Rekap Harian** → pilih siswa/guru → tandai `Sakit`, `Izin`, atau `Dispen` beserta keterangan.
   - Di akhir hari (atau lewat tombol **Proses Alfa Otomatis**), seluruh siswa/guru aktif yang belum memiliki catatan masuk dan bukan hari libur otomatis tercatat sebagai **Alfa** agar laporan 100% tertutup tanpa celah siswa yang "hilang dari rekap".
5. **Mutasi Data & Kenaikan Kelas (Acak Rombel Mudah):**
   - **Mutasi Masuk / Pindah Kelas / Keluar:** Upload cepat per kelas (menambah siswa baru atau memperbarui rombel), pindah kelas satuan/massal, atau arsipkan siswa mutasi keluar/lulus tanpa menghapus riwayat absensi lama mereka.
   - **Wizard Kenaikan Kelas & Acak Rombel:**
     - Langkah 1: Pilih tingkat asal (misal seluruh siswa Kelas 7A–7E) dan target tingkat tujuan (Kelas 8A–8E), atau Kelas 9 → status **Lulus / Alumni**.
     - Langkah 2: Pilih mode penempatan: **Acak Merata Seimbang Gender (L/P)**, **Acak Murni**, atau **Naik Tetap Rombel Asal**.
     - Langkah 3: Tinjau hasil simulasi pembagian kelas di layar (bisa geser/tukar siswa secara manual bila ada catatan khusus) → klik **Terapkan Kenaikan Kelas** → seluruh riwayat mutasi tercatat otomatis di `LogMutasi` dan kartu/kelas siswa terupdate seketika.
6. **Cetak Kartu & Laporan Anti-Celah:**
   - **Cetak Kartu Pelajar / ID Card Guru:** Filter per kelas atau pilih per orang → cetak kartu berisi Foto, Nama, NISN/NIP, Kelas, dan Barcode/QR.
   - **Pusat Laporan Lengkap:** Lihat & ekspor 7 jenis rekap (Harian Detail + Jam Masuk/Pulang + Foto Bukti, Rekap Bulanan Matriks Tanggal 1–31 per Kelas, Rekap Semester/Rentang Tanggal Bebas, Laporan Khusus Keterlambatan & Alfa, Rekap Persentase Kehadiran per Kelas/Tingkat, Laporan Khusus Kehadiran Guru & Staf, serta Audit Log Siswa Belum Scan/Anomali) dalam format **Excel (.xlsx)** dan **PDF/Cetak Berkop SMPN 6 Bathin Solapan**.

---

### 5. Desain Basis Data
*(Penamaan tabel bersih tanpa karakter `_`, menggunakan indeks kolom tetap `COL` pada layer backend).*

1. **Tabel `DataKelas`**
   - Kolom: `[0] IDKelas` (`KLS-202607-001`), `[1] NamaKelas` (`7A`), `[2] Tingkat` (`7`), `[3] TahunAjaran` (`2026/2027`), `[4] WaliKelas` (`Budi Santoso, S.Pd`), `[5] Kapasitas` (`32`), `[6] Status` (`Aktif`).
2. **Tabel `DataSiswa`**
   - Kolom: `[0] IDSiswa` (`SIS-202607-001`), `[1] NISN` (`0091234567`), `[2] NamaLengkap` (`Ahmad Fauzi`), `[3] JenisKelamin` (`L`), `[4] IDKelas` (`KLS-202607-001`), `[5] NamaKelas` (`7A`), `[6] KodeBarcode` (`SMPN6-S-0091234567`), `[7] FotoProfil` (Base64/Path), `[8] FaceDescriptor` (JSON Array 128-d vector), `[9] StatusSiswa` (`Aktif` / `Mutasi Keluar` / `Lulus`), `[10] NoHPOrtu` (`0812...`), `[11] TerdaftarPada` (`2026-07-15T07:00:00`).
3. **Tabel `DataGuru`**
   - Kolom: `[0] IDGuru` (`GRU-202607-001`), `[1] NIP` (`198501012010011001`), `[2] NamaLengkap` (`Siti Aminah, S.Pd`), `[3] JenisKelamin` (`P`), `[4] Jabatan` (`Guru Mapel / Wali Kelas 7A`), `[5] KelasAmpuan` (`7A`), `[6] KodeBarcode` (`SMPN6-G-198501012010011001`), `[7] FotoProfil`, `[8] FaceDescriptor`, `[9] StatusGuru` (`Aktif` / `Nonaktif`), `[10] TerdaftarPada`.
4. **Tabel `LogPresensi`**
   - Kolom: `[0] IDPresensi` (`PRS-20261202-001`), `[1] Tanggal` (`2026-12-02`), `[2] Kategori` (`Siswa` / `Guru`), `[3] IDSubjek` (`SIS-...` / `GRU-...`), `[4] NomorInduk` (NISN/NIP), `[5] NamaSubjek`, `[6] KelasJabatan` (`7A` / `Wali Kelas`), `[7] JamMasuk` (`07:12:05`), `[8] JamPulang` (`13:30:10`), `[9] StatusKehadiran` (`Hadir` / `Terlambat` / `Izin` / `Sakit` / `Dispen` / `Alfa`), `[10] MenitTerlambat` (`0` / `12`), `[11] MetodeMasuk` (`Wajah` / `Barcode` / `Manual`), `[12] MetodePulang` (`Wajah` / `Barcode` / `-`), `[13] BuktiFotoMasuk` (thumbnail Base64), `[14] Keterangan`, `[15] DicatatOleh`.
5. **Tabel `LogMutasi`**
   - Kolom: `[0] IDMutasi` (`MUT-202612-001`), `[1] Tanggal` (`2026-12-02`), `[2] JenisMutasi` (`Upload Kelas` / `Pindah Kelas` / `Kenaikan & Acak Kelas` / `Mutasi Keluar` / `Lulus`), `[3] IDSiswa`, `[4] NamaSiswa`, `[5] KelasAsal`, `[6] KelasTujuan`, `[7] Keterangan`, `[8] Operator`.
6. **Tabel `JadwalLibur`**
   - Kolom: `[0] IDLibur` (`LBR-202612-001`), `[1] Tanggal` (`2026-12-25`), `[2] Keterangan` (`Hari Raya Natal`), `[3] Jenis` (`Libur Nasional` / `Libur Sekolah`).
7. **Tabel `PengaturanSekolah`**
   - Kolom: `[0] Kunci`, `[1] Nilai` (Nama Sekolah, Alamat/Kop Surat, Nama Kepsek, NIP Kepsek, Tahun Ajaran Aktif, Jam Masuk Siswa, Toleransi Telat Siswa, Jam Pulang Siswa, Jam Masuk Guru, Toleransi Telat Guru, Jam Pulang Guru, Hari Aktif Sekolah, PIN Kiosk, Ambang Kemiripan Wajah).
8. **Tabel `AkunPengguna`**
   - Kolom: `[0] IDAkun` (`USR-202607-001`), `[1] Username`, `[2] PasswordHash`, `[3] NamaTampil`, `[4] Peran` (`Admin` / `GuruPiket`), `[5] KelasBinaan`, `[6] Status`.

---

### 6. Aturan Validasi & Logika Khusus
1. **Validasi Pendaftaran & Kelas:**
   - Scan Wajah dan Barcode **hanya menerima** Guru dan Siswa berstatus `Aktif` yang sudah terdaftar pada database dan memiliki kelas/jabatan valid. Barcode asing atau wajah tidak dikenal ditolak dengan pesan jelas dan log percobaan gagal.
   - Upload Excel per kelas memvalidasi duplikasi `NISN` / `KodeBarcode` dan otomatis membuatkan kelas baru jika belum ada (atau mencocokkan kelas yang dipilih).
2. **Aturan Presensi Masuk, Pulang & Cooldown:**
   - **Cooldown Scan Berulang:** Mencegah duplikasi tidak sengaja jika siswa berdiri di depan kamera selama 3 menit setelah scan masuk.
   - **Otomatisasi Masuk vs Pulang:**
     - Sebelum batas jam mulai pulang (misal `< 11:30`): scan dicatat sebagai **Absen Masuk**. Jika melewati `JamMasuk + ToleransiMenit`, status otomatis menjadi **Terlambat** dan `MenitTerlambat` dihitung otomatis.
     - Setelah atau sama dengan batas jam pulang (`>= 11:30`): jika sudah ada catatan masuk hari ini, sistem mengisi `JamPulang` dan `MetodePulang`. Jika belum pernah scan masuk hari itu, sistem memberi peringatan *"Belum tercatat masuk pagi"* lalu tetap mencatat sesuai kebijakan piket/opsi cepat.
   - **Penutupan Celah Harian (Auto-Alfa):** Tombol **Tutup Absen Harian / Generate Alfa** mengecek seluruh Siswa & Guru `Aktif` pada hari sekolah efektif (bukan akhir pekan/tanggal di `JadwalLibur`) yang belum punya baris di `LogPresensi`, lalu otomatis mengisi status `Alfa`.
3. **Penomoran ID Unik Otomatis (Anti-Tabrakan):**
   - Menggunakan format `PREFIX-YYYYMMDD-XXX` (untuk transaksi harian seperti `PRS-20261202-001`) dan `PREFIX-YYYYMM-XXX` (untuk master/mutasi seperti `MUT-202612-001`).
   - Dihitung di backend dengan memindai nomor urut tertinggi (`MAX + 1`) dan dilindungi mekanisme penguncian transaksi (`Mutex/Lock`) agar aman dari benturan.
4. **Algoritma Acak Kenaikan Kelas Seimbang:**
   - Mengelompokkan siswa berdasarkan jenis kelamin (`L` dan `P`), mengacak urutan secara adil (*Fisher-Yates Shuffle*), lalu mendistribusikan secara *round-robin* ke daftar kelas tujuan (misal `8A, 8B, 8C, 8D`) sehingga jumlah siswa dan proporsi L/P di tiap rombel baru seimbang, serta masih bisa diedit manual sebelum disimpan permanen.
5. **Search, Filter & Pagination di Backend:**
   - Semua daftar tabel (Siswa, Guru, Log Presensi, Log Mutasi, Laporan) dipaginasi dan difilter di layer backend API (`search`, `kelas`, `kategori`, `status`, `startDate`, `endDate`, `limit`, `offset`).

---

### 7. Rencana Antarmuka (UI/UX Mengadopsi Gambar Referensi)
- **Identitas Visual (Airtable Clean SaaS Aesthetic):**
  - **Latar Belakang & Kanvas:** Topbar putih bersih (`#FFFFFF`, border bawah `#E2E8F0`) + area header/background bergradasi biru langit lembut (`#EEF5FC` → `#D9EBFB`), menciptakan nuansa profesional, lapang, dan modern.
  - **Warna Aksen:** Royal Blue (`#166EE1` / `#2563EB`) untuk tombol utama & fokus aktif; Deep Indigo/Navy (`#2B2264` / `#1E1B4B`) untuk sidebar navigasi workspace; Emerald (`#10B981`), Amber (`#F59E0B`), Rose (`#EF4444`), Sky (`#0EA5E9`), dan Purple (`#8B5CF6`) lembut untuk badge status & grafik.
  - **Komponen Kartu & Tabel:** Sudut membulat halus (`12px–16px`), bayangan lembut (*soft shadow*), grid metrik **2–3 kolom** ringkas (tidak menumpuk vertikal), grafik Donat & Batang interaktif, dan tabel dengan baris lega (*wrap multi-tier*, tidak memotong NISN/Nama/Jam dengan `...`), serta *fluid font scaling* di layar HP.
  - **Navigasi Pintar:** Desktop memakai topbar + sidebar ringkas; Mobile memakai bilah navigasi esensial + tombol menu kanan (`Lainnya` / drawer) yang mudah dijangkau jempol.
  - **Ikonografi:** 100% ikon SVG vektor minimalis tajam (tanpa emoticon berlebihan).
- **Daftar Halaman / Menu Utama:**
  1. **Dashboard Ringkas:** Kartu metrik (Total Siswa/Guru Aktif, % Hadir Hari Ini, Terlambat, Belum Scan), Grafik Donat Kehadiran Siswa & Guru, Grafik Batang Tren 7 Hari / Per Kelas, serta Live Feed 10 scan terbaru.
  2. **Scan Kiosk (Wajah & Barcode):** Split-screen bersih: Kamera Live + Canvas Face Box / Barcode Reader di kiri, Kartu Status Hasil Scan + Foto Terakhir & Riwayat Scan Hari Ini di kanan, plus toggle Kamera Depan/Belakang, USB Barcode Input, dan Mode Layar Penuh Terkunci PIN.
  3. **Registrasi & Master Data (Siswa, Guru, Kelas):** Tabel filter per kelas, Tambah/Edit satuan, tombol **Daftar Wajah via Kamera / Upload Foto**, serta **Cetak Kartu ID Barcode/QR**.
  4. **Mutasi & Kenaikan Kelas:**
     - Tab *Upload Excel/CSV Per Kelas* (download template Excel resmi, preview validasi sebelum simpan).
     - Tab *Mutasi Cepat* (pindah kelas, siswa baru, mutasi keluar).
     - Tab *Wizard Kenaikan Kelas & Acak Rombel* (simulasi interaktif & simpan permanen + log riwayat).
  5. **Input Izin & Rekap Harian:** Input cepat Sakit/Izin/Dispen, tombol *Tutup Hari & Auto-Alfa*, dan tinjau foto bukti scan.
  6. **Pusat Laporan Lengkap (Anti-Celah):** 7 tab laporan terstruktur + filter multi-parameter + Export Excel (`.xlsx`) & Print/PDF Berkop SMPN 6 Bathin Solapan lengkap dengan kolom Tanda Tangan Kepala Sekolah & Koordinator Piket.
  7. **Pengaturan Sekolah & Akun:** Atur Kop Sekolah, Kepala Sekolah, jam masuk/pulang Guru & Siswa, hari libur, PIN Kiosk, serta kelola akun Admin/Guru Piket.

---

### 8. Kriteria Pengujian (Checklist Verifikasi Pengguna)
- [ ] Aplikasi dapat dijalankan dengan 1 klik (`Jalankan-Aplikasi.bat`) di browser Laptop/PC serta diakses responsif di layar HP.
- [ ] Login berfungsi sesuai peran (Admin, Guru Piket, dan Mode Kiosk terkunci PIN).
- [ ] Upload file Excel/CSV data siswa 1 kelas berhasil terbaca rapi, memunculkan preview, dan otomatis menghasilkan kode Barcode/QR unik.
- [ ] Registrasi wajah siswa & guru melalui kamera berhasil menyimpan profil wajah dan dapat dikenali kembali saat scan di Kiosk.
- [ ] Scan Barcode/QR (baik lewat kamera maupun ketik/scanner USB) dan Scan Wajah berhasil mencatat Jam Masuk, mendeteksi Terlambat otomatis, dan mencatat Jam Pulang pada scan sesi pulang.
- [ ] Input Sakit/Izin dan tombol *Auto-Alfa* menutup seluruh daftar siswa/guru aktif tanpa ada nama yang terlewat.
- [ ] Simulasi Kenaikan Kelas berhasil mengacak siswa dari beberapa kelas ke rombel baru secara seimbang L/P, bisa diedit manual, dan memperbarui kelas serta log mutasi tanpa merusak riwayat absensi lama.
- [ ] Cetak Kartu Pelajar/Guru menampilkan Barcode/QR yang valid dan dapat di-scan kembali.
- [ ] Seluruh 7 jenis laporan tampil lengkap tanpa teks terpotong, dapat difilter, diekspor ke `.xlsx`, dan dicetak rapi dengan Kop SMPN 6 Bathin Solapan.

---
## ZONA BAWAH: MASTER CONTEXT & LOGIKA SISTEM TERKINI (LIVING CONTEXT)
---

### Status Arsitektur & Lingkungan Aktif
- **Fase Saat Ini:** Web App Dual-Mode Siap Online (Vercel + Google Sheets GAS API & Mode Lokal PowerShell).
- **Target Deployment:**
  - **Mode Online (Link Publik `https://...`):** Frontend statis di Vercel/Netlify/GitHub Pages (`vercel.json`, `js/config.js`) terhubung ke Backend Web API Google Apps Script (`gas/code.gs`, `gas/setup.gs`) dengan database Google Sheets (8 tab tanpa underscore) serta gerbang login wajib dan token sesi `CacheService`.
  - **Mode Lokal PC Sekolah (Opsional):** Server Lokal PowerShell Zero-Dependency (`server.ps1` pada `http://127.0.0.1:8765`) + `Jalankan-Aplikasi.bat` dengan penyimpanan JSON lokal (`database/*.json`).
- **Target Perangkat:** Responsif Desktop (PC/Laptop Piket & TU) dan Mobile (HP Guru/Wali Kelas).

### Skema Kolom Database Terkini
- `DataKelas`: `[IDKelas, NamaKelas, Tingkat, TahunAjaran, WaliKelas, Kapasitas, Status]`
- `DataSiswa`: `[IDSiswa, NISN, NamaLengkap, JenisKelamin, IDKelas, NamaKelas, KodeBarcode, FotoProfil, FaceDescriptor, StatusSiswa, NoHPOrtu, TerdaftarPada]`
- `DataGuru`: `[IDGuru, NIP, NamaLengkap, JenisKelamin, Jabatan, KelasAmpuan, KodeBarcode, FotoProfil, FaceDescriptor, StatusGuru, TerdaftarPada]`
- `LogPresensi`: `[IDPresensi, Tanggal, Kategori, IDSubjek, NomorInduk, NamaSubjek, KelasJabatan, JamMasuk, JamPulang, StatusKehadiran, MenitTerlambat, MetodeMasuk, MetodePulang, BuktiFotoMasuk, Keterangan, DicatatOleh]`
- `LogMutasi`: `[IDMutasi, Tanggal, JenisMutasi, IDSiswa, NamaSiswa, KelasAsal, KelasTujuan, Keterangan, Operator]`
- `JadwalLibur`: `[IDLibur, Tanggal, Keterangan, Jenis]`
- `PengaturanSekolah`: `[Kunci, Nilai]`
- `AkunPengguna`: `[IDAkun, Username, PasswordHash, NamaTampil, Peran, KelasBinaan, Status]`

### Logika Bisnis & Formula Hitung Terkini
- **Penentuan Status Masuk:** `JamScan <= (JamMasuk + ToleransiMenit)` → `Hadir` (`MenitTerlambat = 0`); selain itu → `Terlambat` (`MenitTerlambat = selisih menit`).
- **Penentuan Sesi Masuk vs Pulang:** `JamScan < BatasMulaiPulang` → isi `JamMasuk`; `JamScan >= BatasMulaiPulang` → update `JamPulang` pada record tanggal berjalan (dengan cooldown anti-dobel scan 3 menit).
- **Penutupan Celah Harian (Auto-Alfa):** Setiap `DataSiswa` (`StatusSiswa = Aktif`) dan `DataGuru` (`StatusGuru = Aktif`) pada hari kerja yang tidak ada di `LogPresensi` tanggal tersebut otomatis dibuatkan record `Alfa`.
- **Acak Kenaikan Kelas Seimbang:** Pisahkan kandidat berdasarkan `JenisKelamin`, lakukan Fisher-Yates shuffle per kelompok, distribusikan secara round-robin ke daftar `KelasTujuan`.

### Log Pembaruan Resmi
- **v1.0 (Implementasi Awal Lengkap):** Seluruh modul Sistem Informasi Presensi SMPN 6 Bathin Solapan dibangun dan diverifikasi (Scan Wajah & Barcode, Upload Excel Per Kelas, Acak Kenaikan Kelas Seimbang L/P, Cetak Kartu ID, dan 7 Laporan Anti-Celah).
- **v1.1 (Migrasi Web App Online — Vercel + Google Sheets GAS):** Penambahan `gas/setup.gs` (Safe Migration 8 tab tanpa `_`), `gas/code.gs` (Web API dengan `COL` mapping, `LockService`, dan autentikasi token sesi), `js/config.js`, `vercel.json`, *adapter* Dual-Mode pada `js/api.js` (`text/plain;charset=utf-8` anti-CORS), kompresi foto bukti < 25 KB untuk batas sel Sheets pada `js/scanner.js`, serta Gerbang Login Wajib & Backup JSON via API pada `js/app.js`.
