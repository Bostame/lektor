#![forbid(unsafe_code)]
#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

fn main() {
    if let Err(err) = lektor_desktop_lib::run() {
        eprintln!("Lektor desktop runtime error: {err}");
        std::process::exit(1);
    }
}
