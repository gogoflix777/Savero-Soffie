//! Embeds `assets/savero-soffie.ico` as Windows PE executable icon resource (`32512` & `1`)
//! on both `windows-gnu` (MinGW `windres`) and `windows-msvc` (`rc.exe` / Windows SDK)
//! with zero external build-dependencies.

use std::env;
use std::path::PathBuf;
use std::process::Command;

fn main() {
    println!("cargo:rerun-if-changed=../../assets/savero-soffie.ico");
    println!("cargo:rerun-if-changed=build.rs");

    if env::var("CARGO_CFG_TARGET_OS").as_deref() != Ok("windows") {
        return;
    }

    let Ok(out_dir) = env::var("OUT_DIR").map(PathBuf::from) else {
        return;
    };
    let manifest_dir = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let ico_path = manifest_dir
        .join("..")
        .join("..")
        .join("assets")
        .join("savero-soffie.ico");
    if !ico_path.exists() {
        return;
    }

    let ico_escaped = ico_path.to_string_lossy().replace('\\', "/");
    let rc_path = out_dir.join("savero_icon.rc");
    // Embed under ID 1 (Windows Explorer `.exe` icon) AND 32512 (`IDI_APPLICATION` for Dioxus/tao)
    let rc_content = format!("1 ICON \"{ico_escaped}\"\n32512 ICON \"{ico_escaped}\"\n");
    if std::fs::write(&rc_path, rc_content).is_err() {
        return;
    }

    let target_env = env::var("CARGO_CFG_TARGET_ENV").unwrap_or_default();
    if target_env == "gnu" {
        let obj_path = out_dir.join("savero_icon.o");
        let ok = Command::new("windres")
            .args([
                rc_path.to_string_lossy().as_ref(),
                "-O",
                "coff",
                "-o",
                obj_path.to_string_lossy().as_ref(),
            ])
            .status()
            .is_ok_and(|s| s.success());
        if ok && obj_path.exists() {
            println!("cargo:rustc-link-arg={}", obj_path.display());
        }
    } else if target_env == "msvc" {
        let res_path = out_dir.join("savero_icon.res");
        let rc_bin = find_msvc_rc().unwrap_or_else(|| PathBuf::from("rc.exe"));
        let ok = Command::new(&rc_bin)
            .args([
                "/nologo",
                "/fo",
                res_path.to_string_lossy().as_ref(),
                rc_path.to_string_lossy().as_ref(),
            ])
            .status()
            .is_ok_and(|s| s.success());
        if ok && res_path.exists() {
            println!("cargo:rustc-link-arg={}", res_path.display());
        } else {
            println!(
                "cargo:warning=Could not compile Windows icon resource with {}",
                rc_bin.display()
            );
        }
    }
}

fn find_msvc_rc() -> Option<PathBuf> {
    if Command::new("rc.exe").arg("/?").output().is_ok() {
        return Some(PathBuf::from("rc.exe"));
    }
    let kits_bin = PathBuf::from(r"C:\Program Files (x86)\Windows Kits\10\bin");
    let mut candidates: Vec<PathBuf> = std::fs::read_dir(&kits_bin)
        .ok()?
        .filter_map(Result::ok)
        .map(|e| e.path().join("x64").join("rc.exe"))
        .filter(|p| p.is_file())
        .collect();
    candidates.sort();
    candidates.pop()
}
