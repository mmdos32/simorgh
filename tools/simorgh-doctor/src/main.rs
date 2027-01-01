//! simorgh-doctor: quick health check for a Simorgh system.
//! Prints one ok/warn/fail line per check and a summary.
//! Exit code is nonzero when any check fails. No sudo needed;
//! a few checks say when sudo would show more.

use std::fs;
use std::path::{Path, PathBuf};
use std::process::{Command, ExitCode, Stdio};
use std::time::{SystemTime, UNIX_EPOCH};

#[derive(Default)]
struct Report {
    ok: u32,
    warn: u32,
    fail: u32,
}

impl Report {
    fn ok(&mut self, msg: String) {
        println!("  ok    {msg}");
        self.ok += 1;
    }
    fn warn(&mut self, msg: String) {
        println!("  warn  {msg}");
        self.warn += 1;
    }
    fn fail(&mut self, msg: String) {
        println!("  FAIL  {msg}");
        self.fail += 1;
    }
}

/// Run a command, return (success, stdout). Stderr is discarded,
/// matching the old shell version's `2>/dev/null` everywhere.
fn run(cmd: &str, args: &[&str]) -> (bool, String) {
    match Command::new(cmd).args(args).stderr(Stdio::null()).output() {
        Ok(out) => (
            out.status.success(),
            String::from_utf8_lossy(&out.stdout).into_owned(),
        ),
        Err(_) => (false, String::new()),
    }
}

/// First whitespace-separated token of each line, like `awk '{print $1}'`.
fn first_tokens(text: &str) -> Vec<&str> {
    text.lines()
        .filter_map(|line| line.split_whitespace().next())
        .collect()
}

/// Join unit names the way `tr '\n' ' '` did: space after each.
fn join_units(units: &[&str]) -> String {
    let mut s = String::new();
    for unit in units {
        s.push_str(unit);
        s.push(' ');
    }
    s
}

/// Count journal error lines, ignoring the harmless VM TDX line.
fn journal_error_count(text: &str) -> usize {
    text.lines()
        .filter(|line| !line.contains("virt/tdx: TDX not supported"))
        .count()
}

/// Version token from `pacman -Q <pkg>` output ("name version").
fn pacman_version(text: &str) -> Option<&str> {
    text.split_whitespace().nth(1)
}

/// Latest snapshot date from `snapper -c root list --columns date`:
/// skip the two header lines, drop blank lines, take the last.
fn latest_snapshot_date(text: &str) -> Option<&str> {
    text.lines()
        .skip(2)
        .map(str::trim)
        .filter(|line| !line.is_empty())
        .last()
}

/// Parse `df --output=pcent /` output into a percentage number.
fn df_use_pct(text: &str) -> u32 {
    text.lines()
        .last()
        .map(|line| {
            line.chars()
                .filter(char::is_ascii_digit)
                .collect::<String>()
        })
        .and_then(|digits| digits.parse().ok())
        .unwrap_or(0)
}

/// Parse `df -h --output=avail /` output into the free-space string.
fn df_avail(text: &str) -> String {
    text.lines()
        .last()
        .map(|line| line.chars().filter(|c| !c.is_whitespace()).collect())
        .unwrap_or_default()
}

/// Boot time from `systemd-analyze` output ("... = 4.321s ...").
fn boot_time(text: &str) -> Option<&str> {
    let after_eq = text.split("= ").nth(1)?;
    let token = after_eq.split_whitespace().next()?;
    let secs = token.strip_suffix('s')?;
    if !secs.is_empty() && secs.chars().all(|c| c.is_ascii_digit() || c == '.') {
        Some(token)
    } else {
        None
    }
}

/// Collect up to `limit` *.pacnew files under a directory tree,
/// like `find /etc -name '*.pacnew' | head -5`. Unreadable
/// directories are skipped silently.
fn find_pacnew(dir: &Path, limit: usize, found: &mut Vec<PathBuf>) {
    if found.len() >= limit {
        return;
    }
    let Ok(entries) = fs::read_dir(dir) else {
        return;
    };
    for entry in entries.flatten() {
        if found.len() >= limit {
            return;
        }
        let path = entry.path();
        let is_dir = entry.file_type().map(|t| t.is_dir()).unwrap_or(false);
        if is_dir {
            find_pacnew(&path, limit, found);
        } else if path
            .file_name()
            .and_then(|n| n.to_str())
            .is_some_and(|n| n.ends_with(".pacnew"))
        {
            found.push(path);
        }
    }
}

fn check_failed_units(report: &mut Report) {
    let (_, out) = run("systemctl", &["--failed", "--no-legend", "--plain"]);
    let units = first_tokens(&out);
    if units.is_empty() {
        report.ok("no failed system services".to_string());
    } else {
        report.fail(format!("failed system services: {}", join_units(&units)));
    }
}

fn check_failed_user_units(report: &mut Report) {
    let (in_session, _) = run("systemctl", &["--user", "show-environment"]);
    if !in_session {
        report.warn("no user session here, user services not checked".to_string());
        return;
    }
    let (_, out) = run(
        "systemctl",
        &["--user", "--failed", "--no-legend", "--plain"],
    );
    let units = first_tokens(&out);
    if units.is_empty() {
        report.ok("no failed user services".to_string());
    } else {
        report.fail(format!("failed user services: {}", join_units(&units)));
    }
}

fn check_journal(report: &mut Report) {
    let (_, out) = run("journalctl", &["-b", "-p", "err", "--no-pager", "-q"]);
    let errs = journal_error_count(&out);
    if errs == 0 {
        report.ok("no errors in this boot's journal".to_string());
    } else if errs <= 5 {
        report.warn(format!(
            "{errs} error line(s) in this boot's journal (journalctl -b -p err)"
        ));
    } else {
        report.fail(format!(
            "{errs} error lines in this boot's journal (journalctl -b -p err)"
        ));
    }
}

fn check_pacman_db(report: &mut Report) {
    let (ok, _) = run("pacman", &["-Dk"]);
    if ok {
        report.ok("pacman database is consistent".to_string());
    } else {
        report.fail("pacman database problems (run: sudo pacman -Dk)".to_string());
    }
}

fn check_packages(report: &mut Report) {
    for pkg in ["simorgh-core", "simorgh-welcome", "simorgh-keyring"] {
        let (_, out) = run("pacman", &["-Q", pkg]);
        match pacman_version(&out) {
            Some(ver) => report.ok(format!("{pkg} {ver} installed")),
            None => report.fail(format!("{pkg} is not installed")),
        }
    }
}

fn check_repo(report: &mut Report) {
    let reachable = [
        "https://updates.simorghlinux.ir/x86_64/simorgh.db",
        "https://simorgh.hesabist-app.ir/x86_64/simorgh.db",
    ]
    .iter()
    .any(|url| {
        run(
            "curl",
            &[
                "-fsSL",
                "--connect-timeout",
                "5",
                "--max-time",
                "15",
                "-o",
                "/dev/null",
                url,
            ],
        )
        .0
    });
    if reachable {
        report.ok("Simorgh update repo is reachable".to_string());
    } else {
        report.warn("Simorgh update repo not reachable (offline, or filtered network)".to_string());
    }
}

fn check_signing_key(report: &mut Report) {
    let (_, out) = run("pacman-key", &["--list-keys"]);
    if out.to_lowercase().contains("simorgh packages") {
        report.ok("Simorgh signing key is trusted".to_string());
    } else {
        report.fail("Simorgh signing key not found in pacman keyring".to_string());
    }
}

fn check_snapper(report: &mut Report) {
    let (has_config, _) = run("snapper", &["-c", "root", "list"]);
    if !has_config {
        report.warn("no Snapper root config (snapshots off; sudo would confirm)".to_string());
        return;
    }
    let (_, out) = run("snapper", &["-c", "root", "list", "--columns", "date"]);
    let Some(latest) = latest_snapshot_date(&out) else {
        report.warn("Snapper root config present but no snapshots yet".to_string());
        return;
    };
    let (_, epoch_out) = run("date", &["-d", latest, "+%s"]);
    let latest_epoch: i64 = epoch_out.trim().parse().unwrap_or(0);
    if latest_epoch <= 0 {
        report.ok("Snapper root config present".to_string());
        return;
    }
    let now_epoch = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs() as i64)
        .unwrap_or(0);
    let age_days = (now_epoch - latest_epoch) / 86400;
    if age_days <= 14 {
        report.ok(format!(
            "Snapper root config present, latest snapshot {age_days}d old"
        ));
    } else {
        report.warn(format!("latest snapshot is {age_days} days old"));
    }
}

fn check_disk(report: &mut Report) {
    let (_, pct_out) = run("df", &["--output=pcent", "/"]);
    let (_, avail_out) = run("df", &["-h", "--output=avail", "/"]);
    let use_pct = df_use_pct(&pct_out);
    let avail = df_avail(&avail_out);
    let msg = format!("root filesystem {use_pct}% full ({avail} free)");
    if use_pct >= 95 {
        report.fail(msg);
    } else if use_pct >= 85 {
        report.warn(msg);
    } else {
        report.ok(msg);
    }
}

fn check_pacnew(report: &mut Report) {
    let mut found = Vec::new();
    find_pacnew(Path::new("/etc"), 5, &mut found);
    if found.is_empty() {
        report.ok("no .pacnew config files waiting".to_string());
    } else {
        let mut list = String::new();
        for path in &found {
            list.push_str(&path.display().to_string());
            list.push(' ');
        }
        report.warn(format!(".pacnew files to merge: {list}"));
    }
}

fn check_kernel(report: &mut Report) {
    let release = fs::read_to_string("/proc/sys/kernel/osrelease")
        .map(|s| s.trim().to_string())
        .unwrap_or_default();
    if Path::new(&format!("/usr/lib/modules/{release}")).is_dir() {
        report.ok(format!(
            "running kernel {release} matches installed modules"
        ));
    } else {
        report.warn("kernel was updated; reboot when ready".to_string());
    }
}

/// Boot files a GRUB config loads via linux/initrd lines, in
/// order. Snapshot entries can point inside a snapshot subvolume
/// (/@snapshots/...); those live on the btrfs root, not on the
/// boot partition, so only plain boot-partition paths are kept.
fn grub_boot_files(cfg: &str) -> Vec<&str> {
    cfg.lines()
        .filter_map(|line| {
            let mut parts = line.split_whitespace();
            match parts.next() {
                Some("initrd") => Some(parts.collect::<Vec<_>>()),
                Some("linux") => Some(parts.take(1).collect::<Vec<_>>()),
                _ => None,
            }
        })
        .flatten()
        .filter(|f| f.starts_with('/') && !f.contains("@snapshots") && !f.contains("/snapshot/"))
        .collect()
}

/// True when the snapshots directory holds at least one numbered
/// snapshot, so the GRUB snapshots submenu should exist.
fn snapshots_exist(dir: &Path) -> bool {
    fs::read_dir(dir)
        .map(|entries| {
            entries.flatten().any(|e| {
                e.file_name()
                    .to_str()
                    .is_some_and(|n| !n.is_empty() && n.chars().all(|c| c.is_ascii_digit()))
            })
        })
        .unwrap_or(false)
}

fn check_boot_files(report: &mut Report) {
    // A stale initrd line (e.g. a removed microcode image) makes
    // GRUB abort the boot, so every referenced file must exist.
    // The snapshot entries live in grub-btrfs.cfg, not grub.cfg,
    // so both files are checked; a missing snapshots submenu
    // while snapshots exist means the recovery path is gone.
    let cfg_path =
        std::env::var("SIMORGH_GRUB_CFG").unwrap_or_else(|_| "/boot/grub/grub.cfg".to_string());
    let boot_root = std::env::var("SIMORGH_BOOT_ROOT").unwrap_or_else(|_| "/boot".to_string());
    let btrfs_cfg_path = std::env::var("SIMORGH_GRUB_BTRFS_CFG").unwrap_or_else(|_| {
        Path::new(&cfg_path)
            .parent()
            .map(|d| d.join("grub-btrfs.cfg").display().to_string())
            .unwrap_or_else(|| "/boot/grub/grub-btrfs.cfg".to_string())
    });
    let snapshots_dir =
        std::env::var("SIMORGH_SNAPSHOTS_DIR").unwrap_or_else(|_| "/.snapshots".to_string());
    let Ok(cfg) = fs::read_to_string(&cfg_path) else {
        report.warn("grub.cfg not found, boot files not checked".to_string());
        return;
    };
    let btrfs_cfg = fs::read_to_string(&btrfs_cfg_path).unwrap_or_default();
    let missing: Vec<&str> = grub_boot_files(&cfg)
        .into_iter()
        .chain(grub_boot_files(&btrfs_cfg))
        .filter(|f| !Path::new(&format!("{boot_root}{f}")).exists())
        .collect();
    if missing.is_empty() {
        report.ok("every boot file in grub.cfg exists".to_string());
    } else {
        report.fail(format!(
            "GRUB config references missing boot file(s): {} (run: sudo grub-mkconfig -o /boot/grub/grub.cfg)",
            missing.join(" ")
        ));
    }
    if snapshots_exist(Path::new(&snapshots_dir)) {
        if cfg.contains("Simorgh snapshots") && btrfs_cfg.contains("menuentry") {
            report.ok("GRUB snapshots submenu present".to_string());
        } else {
            report.warn(
                "snapshots exist but GRUB snapshots submenu is missing (run: sudo simorgh-update)"
                    .to_string(),
            );
        }
    }
}

fn check_boot_time(report: &mut Report) {
    let (_, out) = run("systemd-analyze", &[]);
    match boot_time(&out) {
        Some(time) => report.ok(format!("last boot took {time}")),
        None => report.warn("boot time unavailable".to_string()),
    }
}

fn main() -> ExitCode {
    let mut report = Report::default();
    println!("simorgh-doctor: checking this system");
    check_failed_units(&mut report);
    check_failed_user_units(&mut report);
    check_journal(&mut report);
    check_pacman_db(&mut report);
    check_packages(&mut report);
    check_repo(&mut report);
    check_signing_key(&mut report);
    check_snapper(&mut report);
    check_disk(&mut report);
    check_pacnew(&mut report);
    check_kernel(&mut report);
    check_boot_files(&mut report);
    check_boot_time(&mut report);
    println!(
        "simorgh-doctor: {} ok, {} warning(s), {} failure(s)",
        report.ok, report.warn, report.fail
    );
    if report.fail == 0 {
        ExitCode::SUCCESS
    } else {
        ExitCode::FAILURE
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn first_tokens_takes_unit_names() {
        let out = "foo.service loaded failed failed Foo\nbar.service loaded failed failed Bar\n";
        assert_eq!(first_tokens(out), ["foo.service", "bar.service"]);
        assert!(first_tokens("").is_empty());
    }

    #[test]
    fn join_units_keeps_trailing_space() {
        assert_eq!(
            join_units(&["a.service", "b.service"]),
            "a.service b.service "
        );
    }

    #[test]
    fn journal_count_ignores_tdx() {
        let out = "kernel: virt/tdx: TDX not supported by the host platform\napp: boom\n";
        assert_eq!(journal_error_count(out), 1);
        assert_eq!(journal_error_count(""), 0);
    }

    #[test]
    fn pacman_version_parses() {
        assert_eq!(
            pacman_version("simorgh-core 0.4.2.1-1\n"),
            Some("0.4.2.1-1")
        );
        assert_eq!(pacman_version(""), None);
    }

    #[test]
    fn latest_snapshot_skips_headers() {
        let out = "Date\n----\n2026-12-29 05:00:00\n2026-12-31 07:00:00\n";
        assert_eq!(latest_snapshot_date(out), Some("2026-12-31 07:00:00"));
        assert_eq!(latest_snapshot_date("Date\n----\n"), None);
    }

    #[test]
    fn df_parsing() {
        assert_eq!(df_use_pct("Use%\n 42%\n"), 42);
        assert_eq!(df_use_pct(""), 0);
        assert_eq!(df_avail("Avail\n 12G\n"), "12G");
    }

    #[test]
    fn grub_boot_files_parses() {
        let cfg = "menuentry 'Simorgh' {\n  linux /vmlinuz-linux root=UUID=x\n  initrd /intel-ucode.img /amd-ucode.img /initramfs-linux.img\n}\n";
        assert_eq!(
            grub_boot_files(cfg),
            [
                "/vmlinuz-linux",
                "/intel-ucode.img",
                "/amd-ucode.img",
                "/initramfs-linux.img"
            ]
        );
        assert!(grub_boot_files("").is_empty());
    }

    #[test]
    fn grub_boot_files_skips_snapshot_paths() {
        let cfg = "menuentry 'snap' {\n  linux /@snapshots/1/snapshot/boot/vmlinuz-linux root=UUID=x\n  initrd /intel-ucode.img /initramfs-linux.img\n}\n";
        assert_eq!(
            grub_boot_files(cfg),
            ["/intel-ucode.img", "/initramfs-linux.img"]
        );
    }

    #[test]
    fn snapshots_exist_needs_numbered_entry() {
        let dir = std::env::temp_dir().join("simorgh-doctor-snap-test");
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(dir.join("1")).unwrap();
        assert!(snapshots_exist(&dir));
        fs::remove_dir_all(dir.join("1")).unwrap();
        assert!(!snapshots_exist(&dir));
        let _ = fs::remove_dir_all(&dir);
        assert!(!snapshots_exist(Path::new("/nonexistent-simorgh")));
    }

    #[test]
    fn boot_time_parsing() {
        let out = "Startup finished in 1.2s (kernel) + 3.1s (userspace) = 4.321s\n";
        assert_eq!(boot_time(out), Some("4.321s"));
        assert_eq!(boot_time("no data"), None);
    }
}
