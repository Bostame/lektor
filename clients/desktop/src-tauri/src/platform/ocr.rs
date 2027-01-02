//! 100% local, zero-temp-file clipboard image OCR for Windows (`WinRT` `OcrEngine`) and Linux (`tesseract`).

use std::path::{Path, PathBuf};
#[cfg(any(target_os = "windows", target_os = "linux"))]
use std::sync::OnceLock;
use std::time::UNIX_EPOCH;
use tauri::AppHandle;

#[cfg(any(target_os = "windows", target_os = "linux"))]
static OCR_AVAILABLE: OnceLock<bool> = OnceLock::new();

#[cfg(any(target_os = "windows", target_os = "linux", test))]
const MAX_OCR_IMAGE_BYTES: usize = 25 * 1024 * 1024;
#[cfg(any(target_os = "windows", target_os = "linux"))]
const MAX_OCR_IMAGE_BYTES_U64: u64 = 25 * 1024 * 1024;
const SUPPORTED_IMAGE_EXTS: &[&str] = &["png", "jpg", "jpeg", "webp", "bmp", "tif", "tiff", "gif"];

fn is_supported_image_path(path: &Path) -> bool {
    let Some(ext) = path.extension().and_then(|e| e.to_str()) else {
        return false;
    };
    SUPPORTED_IMAGE_EXTS
        .iter()
        .any(|allowed| ext.eq_ignore_ascii_case(allowed))
}

fn percent_decode_path(raw: &str) -> String {
    let bytes = raw.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%' && i + 2 < bytes.len() {
            let h1 = char::from(bytes[i + 1]).to_digit(16);
            let h2 = char::from(bytes[i + 2]).to_digit(16);
            if let (Some(a), Some(b)) = (h1, h2) {
                if let Ok(decoded_byte) = u8::try_from((a << 4) | b) {
                    out.push(decoded_byte);
                    i += 3;
                    continue;
                }
            }
        }
        out.push(bytes[i]);
        i += 1;
    }
    String::from_utf8_lossy(&out).into_owned()
}

pub(crate) fn parse_image_file_uri(text: &str) -> Option<PathBuf> {
    if text.len() > 8192 {
        return None;
    }
    for line in text.lines().map(str::trim).filter(|l| !l.is_empty()) {
        if !line
            .as_bytes()
            .get(..7)
            .is_some_and(|p| p.eq_ignore_ascii_case(b"file://"))
        {
            continue;
        }
        let rest = &line[7..];
        let without_host = if rest
            .as_bytes()
            .get(..10)
            .is_some_and(|p| p.eq_ignore_ascii_case(b"localhost/"))
        {
            &rest[9..]
        } else {
            rest
        };
        // Must begin with '/' (rejects remote hosts like file://attacker.com/share/img.png).
        if !without_host.starts_with('/') {
            continue;
        }
        let decoded = percent_decode_path(without_host);
        if decoded.contains('\0') {
            continue;
        }
        #[cfg(target_os = "windows")]
        let normalized = {
            let trimmed = decoded.strip_prefix('/').unwrap_or(&decoded);
            if trimmed.starts_with('/') || trimmed.starts_with('\\') {
                continue;
            }
            trimmed.to_owned()
        };
        #[cfg(not(target_os = "windows"))]
        let normalized = {
            if decoded.starts_with("//")
                || decoded.starts_with("/\\")
                || decoded.starts_with("\\\\")
            {
                continue;
            }
            decoded
        };
        let path = PathBuf::from(normalized);
        #[cfg(target_os = "windows")]
        {
            use std::path::{Component, Prefix};
            match path.components().next() {
                Some(Component::Prefix(p)) if matches!(p.kind(), Prefix::Disk(_)) => {}
                _ => continue,
            }
        }
        if is_supported_image_path(&path) {
            return Some(path);
        }
    }
    None
}

fn clipboard_image_file_path(app: &AppHandle) -> Option<PathBuf> {
    use tauri_plugin_clipboard_manager::ClipboardExt as _;
    let text = app.clipboard().read_text().ok()?;
    let path = parse_image_file_uri(&text)?;
    if path.is_file() {
        Some(path)
    } else {
        None
    }
}

#[cfg(any(target_os = "windows", target_os = "linux"))]
fn wait_child_with_timeout(
    mut child: std::process::Child,
    timeout: std::time::Duration,
) -> Option<(std::process::ExitStatus, Vec<u8>)> {
    use std::io::Read as _;

    let reader = child.stdout.take().map(|mut stdout| {
        std::thread::spawn(move || {
            let mut buf = Vec::new();
            let _ = stdout.read_to_end(&mut buf);
            buf
        })
    });
    let deadline = std::time::Instant::now() + timeout;
    loop {
        match child.try_wait() {
            Ok(Some(status)) => {
                let bytes = reader
                    .and_then(|handle| handle.join().ok())
                    .unwrap_or_default();
                return Some((status, bytes));
            }
            Ok(None) => {
                if std::time::Instant::now() >= deadline {
                    let _ = child.kill();
                    let _ = child.wait();
                    return None;
                }
                std::thread::sleep(std::time::Duration::from_millis(25));
            }
            Err(_) => {
                let _ = child.kill();
                let _ = child.wait();
                return None;
            }
        }
    }
}

#[cfg(target_os = "windows")]
fn probe_windows_ocr_available() -> bool {
    use std::os::windows::process::CommandExt as _;
    use std::process::{Command, Stdio};

    let ps_exe =
        crate::platform::resolve_windows_system_exe(r"WindowsPowerShell\v1.0\powershell.exe");
    let script = "[void][Windows.Media.Ocr.OcrEngine, Windows.Foundation, ContentType=WindowsRuntime]; if ([Windows.Media.Ocr.OcrEngine]::AvailableRecognizerLanguages.Count -gt 0) { Write-Output '1' }";
    let Ok(child) = Command::new(ps_exe)
        .args([
            "-NoProfile",
            "-NonInteractive",
            "-WindowStyle",
            "Hidden",
            "-Command",
            script,
        ])
        .creation_flags(0x0800_0000)
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
    else {
        return false;
    };
    let Some((status, stdout)) = wait_child_with_timeout(child, std::time::Duration::from_secs(5))
    else {
        return false;
    };
    status.success() && String::from_utf8_lossy(&stdout).trim() == "1"
}

/// Returns `true` when the host OS has a working local OCR engine installed.
/// Cached once per process so UI/focus checks never spawn subprocesses.
pub(crate) fn is_ocr_available() -> bool {
    #[cfg(target_os = "linux")]
    {
        *OCR_AVAILABLE.get_or_init(|| find_tesseract_bin().is_some())
    }
    #[cfg(target_os = "windows")]
    {
        *OCR_AVAILABLE.get_or_init(probe_windows_ocr_available)
    }
    #[cfg(not(any(target_os = "windows", target_os = "linux")))]
    {
        false
    }
}

fn fnv1a_sample_bytes(bytes: &[u8]) -> u64 {
    let mut hash: u64 = 0xcbf2_9ce4_8422_2325;
    if bytes.is_empty() {
        return hash;
    }
    let step = (bytes.len() / 256).max(1);
    for b in bytes.iter().step_by(step).take(256) {
        hash ^= u64::from(*b);
        hash = hash.wrapping_mul(0x0100_0000_01b3);
    }
    hash
}

/// Returns a lightweight fingerprint for the current clipboard image (or `None` when no image is
/// present or local OCR dependencies are unavailable on this OS).
pub(crate) fn clipboard_image_fingerprint(app: &AppHandle) -> Option<String> {
    use tauri_plugin_clipboard_manager::ClipboardExt as _;
    if !is_ocr_available() {
        return None;
    }
    if let Ok(img) = app.clipboard().read_image() {
        let rgba = img.rgba();
        let sample = fnv1a_sample_bytes(rgba);
        let (w, h, len) = (img.width(), img.height(), rgba.len());
        return Some(format!("bmp:{w}x{h}:{len}:{sample:016x}"));
    }
    if let Some(path) = clipboard_image_file_path(app) {
        let meta = std::fs::metadata(&path).ok()?;
        let mtime = meta
            .modified()
            .ok()
            .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
            .map_or(0, |d| d.as_secs());
        let path_hash = fnv1a_sample_bytes(path.as_os_str().as_encoded_bytes());
        return Some(format!("file:{path_hash:016x}:{}:{mtime}", meta.len()));
    }
    None
}

/// Fast check for whether the clipboard currently holds an image bitmap or a local image `file://` URI
/// AND local OCR dependencies are available on this OS. Never blocks hotkey summon on a cold probe.
pub(crate) fn has_clipboard_image(app: &AppHandle) -> bool {
    use tauri_plugin_clipboard_manager::ClipboardExt as _;
    #[cfg(target_os = "windows")]
    let available = OCR_AVAILABLE.get().copied().unwrap_or(false);
    #[cfg(not(target_os = "windows"))]
    let available = is_ocr_available();
    if !available {
        return false;
    }
    if app.clipboard().read_image().is_ok() {
        return true;
    }
    clipboard_image_file_path(app).is_some()
}

/// Encodes RGBA pixels into an uncompressed 24-bit BMP buffer in memory (zero external crates).
#[cfg(any(target_os = "windows", target_os = "linux", test))]
fn encode_rgba_to_bmp(rgba: &[u8], width: u32, height: u32) -> Result<Vec<u8>, String> {
    if width == 0 || height == 0 {
        return Err("OCR_NO_IMAGE".to_owned());
    }
    let w = usize::try_from(width).map_err(|_| "OCR_NO_IMAGE".to_owned())?;
    let h = usize::try_from(height).map_err(|_| "OCR_NO_IMAGE".to_owned())?;
    let expected_rgba = w
        .checked_mul(h)
        .and_then(|px| px.checked_mul(4))
        .ok_or_else(|| "OCR_NO_IMAGE".to_owned())?;
    if rgba.len() < expected_rgba {
        return Err("OCR_NO_IMAGE".to_owned());
    }
    let row_bytes = w.checked_mul(3).ok_or_else(|| "OCR_NO_IMAGE".to_owned())?;
    let row_stride = row_bytes
        .checked_add(3)
        .ok_or_else(|| "OCR_NO_IMAGE".to_owned())?
        & !3;
    let pixel_bytes = row_stride
        .checked_mul(h)
        .ok_or_else(|| "OCR_NO_IMAGE".to_owned())?;
    let file_size = 54usize
        .checked_add(pixel_bytes)
        .ok_or_else(|| "OCR_NO_IMAGE".to_owned())?;
    if file_size > MAX_OCR_IMAGE_BYTES {
        return Err("Clipboard image is too large for local OCR (max 25 MB).".to_owned());
    }
    let file_size_u32 = u32::try_from(file_size).map_err(|_| "OCR_NO_IMAGE".to_owned())?;
    let pixel_bytes_u32 = u32::try_from(pixel_bytes).map_err(|_| "OCR_NO_IMAGE".to_owned())?;

    let mut out = Vec::with_capacity(file_size);
    // BITMAPFILEHEADER (14 bytes)
    out.extend_from_slice(b"BM");
    out.extend_from_slice(&file_size_u32.to_le_bytes());
    out.extend_from_slice(&0u32.to_le_bytes());
    out.extend_from_slice(&54u32.to_le_bytes());
    // BITMAPINFOHEADER (40 bytes)
    out.extend_from_slice(&40u32.to_le_bytes());
    out.extend_from_slice(&width.to_le_bytes());
    out.extend_from_slice(&height.to_le_bytes());
    out.extend_from_slice(&1u16.to_le_bytes());
    out.extend_from_slice(&24u16.to_le_bytes());
    out.extend_from_slice(&0u32.to_le_bytes());
    out.extend_from_slice(&pixel_bytes_u32.to_le_bytes());
    out.extend_from_slice(&2835u32.to_le_bytes());
    out.extend_from_slice(&2835u32.to_le_bytes());
    out.extend_from_slice(&0u32.to_le_bytes());
    out.extend_from_slice(&0u32.to_le_bytes());

    let pad = row_stride - row_bytes;
    // BMP stores rows bottom-up, BGR pixel order, composited over white for alpha transparency.
    for row in (0..h).rev() {
        let row_start = row * w * 4;
        for col in 0..w {
            let idx = row_start + col * 4;
            let red = u16::from(rgba[idx]);
            let green = u16::from(rgba[idx + 1]);
            let blue = u16::from(rgba[idx + 2]);
            let alpha = u16::from(rgba[idx + 3]);
            let inv = 255 - alpha;
            let br = u8::try_from((red * alpha + 255 * inv) / 255).unwrap_or(255);
            let bg = u8::try_from((green * alpha + 255 * inv) / 255).unwrap_or(255);
            let bb = u8::try_from((blue * alpha + 255 * inv) / 255).unwrap_or(255);
            out.push(bb);
            out.push(bg);
            out.push(br);
        }
        out.resize(out.len() + pad, 0);
    }
    Ok(out)
}

#[cfg(any(target_os = "windows", test))]
fn encode_base64(input: &[u8]) -> String {
    const TABLE: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let mut out = String::with_capacity(input.len().div_ceil(3) * 4);
    for chunk in input.chunks(3) {
        let b0 = u32::from(chunk[0]);
        let b1 = chunk.get(1).copied().map_or(0, u32::from);
        let b2 = chunk.get(2).copied().map_or(0, u32::from);
        let triple = (b0 << 16) | (b1 << 8) | b2;
        out.push(char::from(TABLE[((triple >> 18) & 0x3f) as usize]));
        out.push(char::from(TABLE[((triple >> 12) & 0x3f) as usize]));
        if chunk.len() > 1 {
            out.push(char::from(TABLE[((triple >> 6) & 0x3f) as usize]));
        } else {
            out.push('=');
        }
        if chunk.len() > 2 {
            out.push(char::from(TABLE[(triple & 0x3f) as usize]));
        } else {
            out.push('=');
        }
    }
    out
}

#[cfg(any(target_os = "windows", target_os = "linux"))]
fn read_clipboard_image_bytes(app: &AppHandle) -> Result<Vec<u8>, String> {
    use tauri_plugin_clipboard_manager::ClipboardExt as _;
    if let Ok(img) = app.clipboard().read_image() {
        return encode_rgba_to_bmp(img.rgba(), img.width(), img.height());
    }
    if let Some(path) = clipboard_image_file_path(app) {
        let meta = std::fs::metadata(&path).map_err(|_| "OCR_NO_IMAGE".to_owned())?;
        if meta.len() > MAX_OCR_IMAGE_BYTES_U64 {
            return Err("Clipboard image is too large for local OCR (max 25 MB).".to_owned());
        }
        return std::fs::read(&path).map_err(|_| "OCR_NO_IMAGE".to_owned());
    }
    Err("OCR_NO_IMAGE".to_owned())
}

#[cfg(any(target_os = "linux", test))]
fn tesseract_lang_code(code: &str) -> Option<&'static str> {
    match code.trim().to_ascii_lowercase().as_str() {
        "en" => Some("eng"),
        "de" => Some("deu"),
        "fr" => Some("fra"),
        "es" => Some("spa"),
        "it" => Some("ita"),
        "nl" => Some("nld"),
        "pt" => Some("por"),
        "pl" => Some("pol"),
        "sv" => Some("swe"),
        "tr" => Some("tur"),
        "bn" => Some("ben"),
        _ => None,
    }
}

#[cfg(target_os = "windows")]
fn run_windows_winrt_ocr(image_bytes: &[u8]) -> Result<String, String> {
    use std::io::Write as _;
    use std::os::windows::process::CommandExt as _;
    use std::process::{Command, Stdio};

    let ps_exe =
        crate::platform::resolve_windows_system_exe(r"WindowsPowerShell\v1.0\powershell.exe");
    let script = r#"
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$b64 = [Console]::In.ReadToEnd().Trim()
if ([string]::IsNullOrWhiteSpace($b64)) { exit 0 }
$bytes = [Convert]::FromBase64String($b64)
Add-Type -AssemblyName System.Runtime.WindowsRuntime
$asTaskGeneric = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]
function Await-WinRT($op, $resultType) {
  $task = $asTaskGeneric.MakeGenericMethod($resultType).Invoke($null, @($op))
  $task.Wait() | Out-Null
  return $task.Result
}
[void][Windows.Storage.Streams.InMemoryRandomAccessStream, Windows.Storage.Streams, ContentType=WindowsRuntime]
[void][Windows.Storage.Streams.DataWriter, Windows.Storage.Streams, ContentType=WindowsRuntime]
[void][Windows.Graphics.Imaging.BitmapDecoder, Windows.Graphics.Imaging, ContentType=WindowsRuntime]
[void][Windows.Graphics.Imaging.SoftwareBitmap, Windows.Graphics.Imaging, ContentType=WindowsRuntime]
[void][Windows.Media.Ocr.OcrEngine, Windows.Foundation, ContentType=WindowsRuntime]
[void][Windows.Media.Ocr.OcrResult, Windows.Foundation, ContentType=WindowsRuntime]
$stream = New-Object Windows.Storage.Streams.InMemoryRandomAccessStream
$writer = New-Object Windows.Storage.Streams.DataWriter($stream.GetOutputStreamAt(0))
$writer.WriteBytes($bytes)
Await-WinRT ($writer.StoreAsync()) ([UInt32]) | Out-Null
$stream.Seek(0)
$decoder = Await-WinRT ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($stream)) ([Windows.Graphics.Imaging.BitmapDecoder])
$bitmap = Await-WinRT ($decoder.GetSoftwareBitmapAsync()) ([Windows.Graphics.Imaging.SoftwareBitmap])
$engine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromUserProfileLanguages()
if ($null -eq $engine) { exit 2 }
$result = Await-WinRT ($engine.RecognizeAsync($bitmap)) ([Windows.Media.Ocr.OcrResult])
$lines = $result.Lines | ForEach-Object { $_.Text }
[Console]::Out.Write(($lines -join "`n"))
"#;

    let mut child = Command::new(ps_exe)
        .args([
            "-NoProfile",
            "-NonInteractive",
            "-WindowStyle",
            "Hidden",
            "-Command",
            script,
        ])
        .creation_flags(0x0800_0000)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .map_err(|_| "OCR_NO_TEXT".to_owned())?;

    if let Some(mut stdin) = child.stdin.take() {
        let b64 = encode_base64(image_bytes);
        let _ = stdin.write_all(b64.as_bytes());
    }
    let (status, stdout) = wait_child_with_timeout(child, std::time::Duration::from_secs(20))
        .ok_or_else(|| "OCR_NO_TEXT".to_owned())?;
    if !status.success() {
        return Err("OCR_NO_TEXT".to_owned());
    }
    let text = String::from_utf8_lossy(&stdout).trim().to_owned();
    if text.is_empty() {
        return Err("OCR_NO_TEXT".to_owned());
    }
    Ok(text)
}

#[cfg(target_os = "linux")]
fn find_tesseract_bin() -> Option<PathBuf> {
    for candidate in ["/usr/bin/tesseract", "/usr/local/bin/tesseract"] {
        let p = PathBuf::from(candidate);
        if p.is_file() {
            return Some(p);
        }
    }
    if let Ok(path_var) = std::env::var("PATH") {
        for dir in std::env::split_paths(&path_var) {
            let p = dir.join("tesseract");
            if p.is_file() {
                return Some(p);
            }
        }
    }
    None
}

#[cfg(target_os = "linux")]
fn run_tesseract_once(bin: &Path, image_bytes: &[u8], lang_arg: Option<&str>) -> Option<String> {
    use std::io::Write as _;
    use std::process::{Command, Stdio};

    let mut cmd = Command::new(bin);
    cmd.args(["stdin", "stdout", "--psm", "6"]);
    if let Some(lang) = lang_arg {
        cmd.args(["-l", lang]);
    }
    let mut child = cmd
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .ok()?;
    if let Some(mut stdin) = child.stdin.take() {
        let _ = stdin.write_all(image_bytes);
    }
    let (status, stdout) = wait_child_with_timeout(child, std::time::Duration::from_secs(20))?;
    if !status.success() {
        return None;
    }
    let text = String::from_utf8_lossy(&stdout).trim().to_owned();
    if text.is_empty() {
        None
    } else {
        Some(text)
    }
}

#[cfg(target_os = "linux")]
fn run_linux_tesseract_ocr(
    image_bytes: &[u8],
    preferred_languages: &[String],
) -> Result<String, String> {
    let bin = find_tesseract_bin().ok_or_else(|| "OCR_LINUX_INSTALL".to_owned())?;
    let mut mapped: Vec<&str> = Vec::new();
    for lang in preferred_languages {
        if let Some(tess) = tesseract_lang_code(lang) {
            if !mapped.contains(&tess) {
                mapped.push(tess);
            }
        }
    }
    if !mapped.is_empty() {
        let combined = mapped.join("+");
        if let Some(text) = run_tesseract_once(&bin, image_bytes, Some(&combined)) {
            return Ok(text);
        }
    }
    if let Some(text) = run_tesseract_once(&bin, image_bytes, None) {
        return Ok(text);
    }
    Err("OCR_NO_TEXT".to_owned())
}

/// Extracts text locally from the current clipboard image (100% offline, zero temp files).
pub(crate) fn extract_clipboard_text(
    app: &AppHandle,
    preferred_languages: &[String],
) -> Result<String, String> {
    #[cfg(target_os = "windows")]
    {
        let _ = preferred_languages;
        let bytes = read_clipboard_image_bytes(app)?;
        run_windows_winrt_ocr(&bytes)
    }
    #[cfg(target_os = "linux")]
    {
        let bytes = read_clipboard_image_bytes(app)?;
        run_linux_tesseract_ocr(&bytes, preferred_languages)
    }
    #[cfg(not(any(target_os = "windows", target_os = "linux")))]
    {
        let _ = (app, preferred_languages);
        Err("OCR_NO_TEXT".to_owned())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn bmp_encoder_produces_valid_24bit_header_and_size() -> Result<(), String> {
        let rgba = [255u8, 0, 0, 255, 0, 255, 0, 255]; // 2x1 red, green
        let bmp = encode_rgba_to_bmp(&rgba, 2, 1)?;
        assert_eq!(&bmp[0..2], b"BM");
        // 54 header + 1 row of (6 bytes + 2 padding = 8 bytes) = 62 bytes
        assert_eq!(bmp.len(), 62);
        // BGR pixel 0 (red -> 0, 0, 255)
        assert_eq!(&bmp[54..57], &[0, 0, 255]);
        // BGR pixel 1 (green -> 0, 255, 0)
        assert_eq!(&bmp[57..60], &[0, 255, 0]);
        Ok(())
    }

    #[test]
    fn base64_encoder_matches_rfc4648() {
        assert_eq!(encode_base64(b""), "");
        assert_eq!(encode_base64(b"f"), "Zg==");
        assert_eq!(encode_base64(b"fo"), "Zm8=");
        assert_eq!(encode_base64(b"foo"), "Zm9v");
        assert_eq!(encode_base64(b"Lektor"), "TGVrdG9y");
    }

    #[test]
    fn image_file_uri_parser_accepts_screenshots_and_rejects_non_images() {
        #[cfg(not(target_os = "windows"))]
        {
            let parsed = parse_image_file_uri(
                "file:///home/user/Pictures/Screenshot%20from%202027-01-01.png",
            );
            assert!(parsed.is_some());
        }
        #[cfg(target_os = "windows")]
        {
            let parsed = parse_image_file_uri("file:///C:/Users/user/Pictures/shot.png");
            assert!(parsed.is_some());
        }
        assert_eq!(
            parse_image_file_uri("file:///home/user/Documents/notes.txt"),
            None
        );
        assert_eq!(
            parse_image_file_uri("file://attacker.example/share/shot.png"),
            None
        );
        assert_eq!(
            parse_image_file_uri("file://///attacker.example/share/shot.png"),
            None
        );
        assert_eq!(
            parse_image_file_uri(r"file:///\\attacker.example\share\shot.png"),
            None
        );
        assert_eq!(parse_image_file_uri("Hello world"), None);
    }

    #[test]
    fn tesseract_lang_codes_map_supported_languages() {
        assert_eq!(tesseract_lang_code("en"), Some("eng"));
        assert_eq!(tesseract_lang_code("de"), Some("deu"));
        assert_eq!(tesseract_lang_code("bn"), Some("ben"));
        assert_eq!(tesseract_lang_code("unknown"), None);
    }
}
