use serde_json::{json, Value};
use std::{
    collections::HashMap,
    env, fs,
    io::{self, BufRead, BufReader, Write},
    os::unix::{fs::OpenOptionsExt, net::UnixStream},
    path::{Path, PathBuf},
    process::{Command, Stdio},
    thread,
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};

type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;

fn home() -> PathBuf { PathBuf::from(env::var_os("HOME").expect("HOME not set")) }
fn xdg(key: &str, fallback: &str) -> PathBuf {
    env::var_os(key).filter(|s| !s.is_empty()).map(PathBuf::from).unwrap_or_else(|| home().join(fallback))
}
fn config() -> PathBuf { xdg("XDG_CONFIG_HOME", ".config").join("deyra-shell") }
fn state() -> PathBuf { xdg("XDG_STATE_HOME", ".local/state").join("deyra-shell") }
fn stamp() -> u128 { SystemTime::now().duration_since(UNIX_EPOCH).unwrap_or_default().as_nanos() }
fn regular_path(path: &Path) -> Result<()> {
    for p in path.ancestors() {
        if fs::symlink_metadata(p).is_ok_and(|m| m.file_type().is_symlink()) {
            return Err(format!("Symlink-managed path: {}", p.display()).into());
        }
    }
    Ok(())
}
fn atomic_write(path: &Path, data: &[u8], mode: u32) -> Result<()> {
    let dir = path.parent().ok_or("Missing parent directory")?;
    fs::create_dir_all(dir)?;
    let tmp = dir.join(format!(".deyra-{}-{}", std::process::id(), stamp()));
    let result = (|| -> Result<()> {
        let mut f = fs::OpenOptions::new().write(true).create_new(true).mode(mode).open(&tmp)?;
        f.write_all(data)?;
        f.sync_all()?;
        fs::rename(&tmp, path)?;
        Ok(())
    })();
    let _ = fs::remove_file(tmp);
    result
}
fn emit(value: &Value) -> Result<()> {
    let mut out = io::stdout().lock();
    serde_json::to_writer(&mut out, value)?;
    writeln!(out)?;
    out.flush()?;
    Ok(())
}

// Telemetry: read kernel counters directly, use bounded subprocesses only
// for the existing PipeWire and Dunst interfaces.
fn cpu() -> Option<(u64,u64)> {
    let text = fs::read_to_string("/proc/stat").ok()?;
    let v: Vec<u64> = text.lines().next()?.split_whitespace().skip(1).take(8)
        .map(str::parse).collect::<std::result::Result<_,_>>().ok()?;
    if v.len() < 5 { return None; }
    Some((v.iter().sum(), v[3] + v[4]))
}
fn cpu_percent(old: (u64,u64), new: (u64,u64)) -> i64 {
    let total = new.0.saturating_sub(old.0);
    let idle = new.1.saturating_sub(old.1);
    if total == 0 { 0 } else { (100.0 * total.saturating_sub(idle) as f64 / total as f64).round() as i64 }
}
fn memory() -> Option<i64> {
    let text = fs::read_to_string("/proc/meminfo").ok()?;
    let field = |key: &str| text.lines().find_map(|line| line.strip_prefix(key))
        .and_then(|v| v.split_whitespace().next()?.parse::<u64>().ok());
    let total = field("MemTotal:")?;
    let available = field("MemAvailable:")?;
    if total == 0 { return None; }
    Some((100.0 * total.saturating_sub(available) as f64 / total as f64).round() as i64)
}
fn battery() -> (i64,String) {
    if let Ok(paths) = fs::read_dir("/sys/class/power_supply") {
        for p in paths.flatten().map(|e| e.path()) {
            if fs::read_to_string(p.join("type")).is_ok_and(|v| v.trim() == "Battery") {
                if let Ok(cap) = fs::read_to_string(p.join("capacity")) {
                    if let Ok(n) = cap.trim().parse::<i64>() {
                        return (n.clamp(0,100), fs::read_to_string(p.join("status")).unwrap_or_default().trim().to_owned());
                    }
                }
            }
        }
    }
    (-1,String::new())
}
// The same backlight device is used for reading and writing brightness.
fn brightness() -> (i64, String) {
    let Ok(paths) = fs::read_dir("/sys/class/backlight") else { return (-1, String::new()); };
    let mut devices: Vec<_> = paths.flatten().map(|entry| entry.path()).collect();
    devices.sort();
    for path in devices {
        let read = |file: &str| fs::read_to_string(path.join(file)).ok()?.trim().parse::<u64>().ok();
        if let (Some(level), Some(maximum)) = (read("brightness"), read("max_brightness")) {
            if maximum > 0 {
                let percent = (100.0 * level as f64 / maximum as f64).round().clamp(0.0,100.0) as i64;
                return (percent, path.file_name().unwrap_or_default().to_string_lossy().into_owned());
            }
        }
    }
    (-1, String::new())
}
fn network() -> (&'static str,i64) {
    if let Ok(text) = fs::read_to_string("/proc/net/wireless") {
        for l in text.lines().skip(2) {
            if let Some((_, rest)) = l.split_once(':') {
                if let Some(quality) = rest.split_whitespace().nth(1).and_then(|v| v.parse::<f64>().ok()) {
                    if quality > 0.0 { return ("wifi", (quality / 70.0 * 100.0).round().clamp(0.0,100.0) as i64); }
                }
            }
        }
    }
    if let Ok(paths) = fs::read_dir("/sys/class/net") {
        for entry in paths.flatten() {
            if entry.file_name() == "lo" || entry.path().join("wireless").exists() { continue; }
            if fs::read_to_string(entry.path().join("operstate")).is_ok_and(|v| v.trim() == "up") { return ("lan",0); }
        }
    }
    ("offline",0)
}
fn disk() -> Option<i64> {
    // SAFETY: statvfs initializes the provided structure on success.
    let mut raw = std::mem::MaybeUninit::<libc::statvfs>::uninit();
    let rc = unsafe { libc::statvfs(b"/\0".as_ptr().cast(), raw.as_mut_ptr()) };
    if rc != 0 { return None; }
    let v = unsafe { raw.assume_init() };
    if v.f_blocks == 0 { return None; }
    Some((100.0 * v.f_blocks.saturating_sub(v.f_bfree) as f64 / v.f_blocks as f64).round() as i64)
}
fn command(program: &str, args: &[&str]) -> String {
    let Ok(mut child) = Command::new(program).args(args).stdout(Stdio::piped()).stderr(Stdio::null()).spawn() else { return String::new(); };
    let deadline = Instant::now() + Duration::from_millis(1500);
    loop {
        match child.try_wait() {
            Ok(Some(_)) => return child.wait_with_output().ok()
                .filter(|o| o.status.success()).map(|o| String::from_utf8_lossy(&o.stdout).trim().to_owned()).unwrap_or_default(),
            Ok(None) if Instant::now() < deadline => thread::sleep(Duration::from_millis(10)),
            _ => { let _ = child.kill(); let _ = child.wait(); return String::new(); }
        }
    }
}
fn stats(once: bool) -> Result<()> {
    let mut previous = cpu().unwrap_or_default();
    let mut count = 0u64;
    let mut data = json!({"cpu":0,"ram":0,"battery":-1,"batteryStatus":"","disk":0,
        "network":"offline","signal":0,"volume":-1,"muted":false,"brightness":-1,"brightnessDevice":"","notifications":0});
    loop {
        if let Some(now) = cpu() {
            if now.0 > previous.0 { data["cpu"] = json!(cpu_percent(previous, now)); }
            previous = now;
        }
        if let Some(ram) = memory() { data["ram"] = json!(ram); }
        let (kind, signal) = network();
        data["network"] = json!(kind); data["signal"] = json!(signal);
        let (level, device) = brightness();
        data["brightness"] = json!(level); data["brightnessDevice"] = json!(device);
        let audio = command("wpctl", &["get-volume","@DEFAULT_AUDIO_SINK@"]);
        let volume = audio.split_once("Volume:").and_then(|(_,v)| v.split_whitespace().next()?.parse::<f64>().ok())
            .map(|v| (v*100.0).round() as i64).unwrap_or(-1);
        data["volume"] = json!(volume);
        data["muted"] = json!(audio.contains("[MUTED]"));
        data["notifications"] = json!(command("dunstctl", &["count","history"]).parse::<u64>().unwrap_or(0));
        if count % 10 == 0 {
            let (capacity,status) = battery();
            data["battery"] = json!(capacity); data["batteryStatus"] = json!(status);
            if let Some(usage) = disk() { data["disk"] = json!(usage); }
        }
        emit(&data)?;
        if once { return Ok(()); }
        count += 1;
        thread::sleep(Duration::from_secs(2));
    }
}

// XKB descriptions and variants, with a neutral keyboard symbol for
// layouts without a country. The JSON contract matches the old helper.
const COUNTRIES: &str = "AD AE AF AG AI AL AM AO AQ AR AS AT AU AW AX AZ BA BB BD BE BF BG BH BI BJ BL BM BN BO BQ BR BS BT BV BW BY BZ CA CC CD CF CG CH CI CK CL CM CN CO CR CU CV CW CX CY CZ DE DJ DK DM DO DZ EC EE EG EH ER ES ET FI FJ FK FM FO FR GA GB GD GE GF GG GH GI GL GM GN GP GQ GR GS GT GU GW GY HK HM HN HR HT HU ID IE IL IM IN IO IQ IR IS IT JE JM JO JP KE KG KH KI KM KN KP KR KW KY KZ LA LB LC LI LK LR LS LT LU LV LY MA MC MD ME MF MG MH MK ML MM MN MO MP MQ MR MS MT MU MV MW MX MY MZ NA NC NE NF NG NI NL NO NP NR NU NZ OM PA PE PF PG PH PK PL PM PN PR PS PT PW PY QA RE RO RS RU RW SA SB SC SD SE SG SH SI SJ SK SL SM SN SO SR SS ST SV SX SY SZ TC TD TF TG TH TJ TK TL TM TN TO TR TT TV TW TZ UA UG UM US UY UZ VA VC VE VG VI VN VU WF WS YE YT ZA ZM ZW";
fn country(code: &str) -> bool { COUNTRIES.split_whitespace().any(|c| c == code) }
fn flag(code: &str) -> String {
    if !country(code) { return "⌨".to_owned(); }
    code.bytes().filter_map(|b| char::from_u32(0x1f1e6 + u32::from(b - b'A'))).collect()
}
type Catalog = HashMap<String,(String,String)>;
fn child_text<'a,'input>(node: roxmltree::Node<'a,'input>, tag: &str) -> &'a str {
    node.children().find(|n| n.has_tag_name(tag)).and_then(|n| n.text()).unwrap_or("")
}
fn explicit_country(node: roxmltree::Node<'_,'_>) -> String {
    node.children().find(|n| n.has_tag_name("countryList"))
        .map(|n| child_text(n,"iso3166Id").to_ascii_uppercase()).unwrap_or_default()
}
fn catalog_xml(text: &str, found: &mut Catalog) {
    // Standard XKB rules XML declares xkb.dtd; roxmltree does not fetch external resources.
    let options = roxmltree::ParsingOptions { allow_dtd: true, ..Default::default() };
    let Ok(doc) = roxmltree::Document::parse_with_options(text, options) else { return; };
    for layout in doc.descendants().filter(|n| n.has_tag_name("layout")) {
        let Some(item) = layout.children().find(|n| n.has_tag_name("configItem")) else { continue; };
        let code = child_text(item,"name");
        let mut region = if code == "uk" { "GB".to_owned() } else { code.to_ascii_uppercase() };
        if !country(&region) {
            let explicit = explicit_country(item);
            region = if country(&explicit) { explicit } else { String::new() };
        }
        let name = child_text(item,"description");
        if !name.is_empty() { found.entry(name.to_owned()).or_insert((region.clone(),code.to_owned())); }
        for variant in layout.descendants().filter(|n| n.has_tag_name("variant")) {
            if let Some(v) = variant.children().find(|n| n.has_tag_name("configItem")) {
                let description = child_text(v,"description");
                let explicit = explicit_country(v);
                if !description.is_empty() {
                    found.entry(description.to_owned()).or_insert((if country(&explicit) { explicit } else { region.clone() },code.to_owned()));
                }
            }
        }
    }
}
fn catalog() -> Catalog {
    let mut found = Catalog::new();
    let mut roots = vec![];
    if let Some(p) = env::var_os("XKB_CONFIG_ROOT").filter(|p| !p.is_empty()) { roots.push(PathBuf::from(p)); }
    roots.extend([PathBuf::from("/usr/share/X11/xkb"),PathBuf::from("/usr/local/share/X11/xkb")]);
    for root in roots {
        for name in ["evdev.xml","base.xml","evdev.extras.xml","base.extras.xml"] {
            if let Ok(text) = fs::read_to_string(root.join("rules").join(name)) { catalog_xml(&text,&mut found); }
        }
    }
    found
}
fn fallback(name: &str) -> &str {
    match name {
        "Russian"=>"RU","Ukrainian"=>"UA","Danish"=>"DK","German"=>"DE","French"=>"FR",
        "Spanish"=>"ES","Polish"=>"PL","Japanese"=>"JP","Korean"=>"KR","Italian"=>"IT",
        "Portuguese (Brazil)"=>"BR","Portuguese"=>"PT","Swedish"=>"SE","Norwegian"=>"NO",
        "Finnish"=>"FI","Turkish"=>"TR","English (US)"=>"US","English (UK)"=>"GB",
        _ if name.starts_with("English (US,") => "US",
        _ if name.starts_with("English (UK,") => "GB",
        _ => ""
    }
}
fn escape_html(s: &str) -> String { s.replace('&',"&amp;").replace('<',"&lt;").replace('>',"&gt;").replace('"',"&quot;").replace('\'',"&#x27;") }
fn describe(name: &str, entries: &Catalog, index: usize) -> Value {
    let (region, code) = entries.get(name).map(|(r,c)| (r.as_str(),c.as_str())).unwrap_or(("",""));
    let region = if region.is_empty() { fallback(name) } else { region };
    let symbol = flag(region);
    json!({"name":name,"flag":symbol,"code":code,"index":index,"class":"layout",
        "text":escape_html(&format!("{symbol} {name}")),
        "tooltip":escape_html(&format!("{name}\nClick to switch layout"))})
}
fn layout_stream<R: BufRead>(reader: R, entries: &Catalog, mut output: impl FnMut(&Value)->Result<()>) -> Result<()> {
    let mut names: Vec<String> = vec![];
    let mut index: Option<usize> = None;
    let mut last: Option<(usize,String)> = None;
    for line in reader.lines() {
        let line = line?;
        let Ok(e) = serde_json::from_str::<Value>(&line) else { continue; };
        if let Some(s) = e.get("KeyboardLayoutsChanged").and_then(|v| v.get("keyboard_layouts")) {
            if let Some(list) = s["names"].as_array() {
                let parsed = list.iter().map(|v| v.as_str().map(str::to_owned)).collect::<Option<Vec<_>>>();
                if let Some(parsed) = parsed { names = parsed; }
                else { continue; }
            }
            index = s["current_idx"].as_u64().and_then(|v| usize::try_from(v).ok());
        } else if let Some(s) = e.get("KeyboardLayoutSwitched") {
            index = s["idx"].as_u64().and_then(|v| usize::try_from(v).ok());
        } else { continue; }
        if let Some(i) = index {
            if let Some(name) = names.get(i) {
                let key = (i,name.clone());
                if last.as_ref() != Some(&key) { output(&describe(name,entries,i))?; last = Some(key); }
            }
        }
    }
    Ok(())
}
fn layouts(stdin: bool) -> Result<()> {
    let entries = catalog();
    if stdin { return layout_stream(io::stdin().lock(), &entries, emit); }
    let path = env::var_os("NIRI_SOCKET").ok_or("NIRI_SOCKET not set")?;
    let mut socket = UnixStream::connect(path)?;
    socket.write_all(b"\"EventStream\"\n")?;
    let mut reader = BufReader::new(socket);
    let mut reply = String::new();
    reader.read_line(&mut reply)?;
    let response: Value = serde_json::from_str(&reply)?;
    if response.get("Ok").is_none() { return Err(format!("Niri event stream rejected: {reply}").into()); }
    layout_stream(reader, &entries, emit)
}

// Keep the existing bar JSON, module names and Control Center IPC contract.
const MODULES: &[(&str,&str)] = &[("cpu","CPU"),("memory","RAM"),("disk","Disk space"),
    ("custom/notification","Notifications"),("custom/language","Keyboard layout"),
    ("network","Wi-Fi / network"),("pulseaudio","Volume"),("brightness","Brightness"),("tray","System tray / Bluetooth"),("battery","Battery")];
const DEFAULT: &[&str] = &["custom/notification","custom/language","network","pulseaudio","brightness","tray"];
fn add_brightness_module(data: &mut Value) -> bool {
    if data["brightnessModuleAdded"].as_bool() == Some(true) { return false; }
    if let Some(right) = data["modules-right"].as_array_mut() {
        if !right.iter().any(|v| v.as_str() == Some("brightness")) { right.push(json!("brightness")); }
        data["brightnessModuleAdded"] = json!(true);
        return true;
    }
    false
}
fn bar_read(path: &Path) -> Result<Value> {
    if path.exists() {
        let data: Value = serde_json::from_str(&fs::read_to_string(path)?)?;
        if data["modules-right"].as_array().is_none() { return Err("Invalid DEYRA bar configuration".into()); }
        return Ok(data);
    }
    let old = path.parent().and_then(Path::parent).ok_or("Invalid config path")?.join("waybar");
    for name in ["config","config.jsonc"] {
        let Ok(text) = fs::read_to_string(old.join(name)) else { continue; };
        let Ok(value) = serde_json::from_str::<Value>(&text) else { continue; };
        if let Some(values) = value["modules-right"].as_array() {
            let mut selected = Vec::new();
            for key in values.iter().filter_map(Value::as_str) {
                let k = if key == "niri/language" { "custom/language" } else { key };
                if k == "disk" && !values.iter().any(|v| v.as_str() == Some("custom/language")) { continue; }
                if MODULES.iter().any(|(id,_)| *id == k) && !selected.contains(&k) { selected.push(k); }
            }
            return Ok(json!({"modules-right":selected}));
        }
    }
    Ok(json!({"modules-right":DEFAULT}))
}
fn bar_write(path: &Path, data: &Value) -> Result<()> {
    if path.exists() {
        let backup = state().join("backups").join(format!("bar-{}",stamp()));
        fs::create_dir_all(&backup)?;
        fs::copy(path,backup.join("bar.json"))?;
    }
    let mut bytes = serde_json::to_vec_pretty(data)?;
    bytes.push(b'\n');
    atomic_write(path,&bytes,0o600)
}
fn bar_settings(args: &[String]) -> Result<()> {
    let path = config().join("bar.json");
    regular_path(&path)?;
    let mut data = bar_read(&path)?;
    let migrated = add_brightness_module(&mut data);
    let right = data["modules-right"].as_array().ok_or("Invalid modules-right")?;
    match args.first().map(String::as_str) {
        Some("init") if args.len()==1 => { if migrated || !path.exists() { bar_write(&path,&data)?; } }
        Some("get") if args.len()==1 => emit(&data)?,
        Some("list") if args.len()==1 => {
            emit(&json!(MODULES.iter().map(|(key,label)| json!({"key":key,"label":label,
                "enabled":right.iter().any(|v| v.as_str()==Some(*key))})).collect::<Vec<_>>()))?;
        }
        Some("apply") if args.len()==2 => {
            let selection: Value = serde_json::from_str(&args[1])?;
            let selections = selection.as_object().ok_or("Invalid module selection")?;
            if selections.len()!=MODULES.len() || MODULES.iter().any(|(k,_)| !selections.get(*k).is_some_and(Value::is_boolean)) {
                return Err("Invalid module selection".into());
            }
            let updated: Vec<_> = MODULES.iter().filter(|(k,_)| selections.get(*k).and_then(Value::as_bool)==Some(true)).map(|(k,_)| json!(k)).collect();
            if migrated || updated.as_slice() != right.as_slice() || !path.exists() {
                data["modules-right"] = json!(updated);
                bar_write(&path,&data)?;
                let _ = command("quickshell",&["--config","deyra-bar","ipc","call","deyraBar","reloadSettings"]);
            }
            println!("Bar settings saved.");
        }
        _ => return Err("Usage: deyra-bar-settings init | get | list | apply JSON".into())
    }
    Ok(())
}

// Avatar storage: preserve the old pointer, 12 MiB limit, formats and modes.
fn decode_file_path(input: &str) -> Result<PathBuf> {
    if let Some(rest) = input.strip_prefix("file://") {
        let rest = rest.strip_prefix("localhost").unwrap_or(rest);
        if !rest.starts_with('/') { return Err("Only local file URLs are supported".into()); }
        let mut bytes = Vec::new();
        let raw = rest.as_bytes();
        let mut i = 0;
        while i < raw.len() {
            if raw[i] == b'%' {
                let digits = raw.get(i+1..i+3).ok_or("Invalid file URL")?;
                let value = u8::from_str_radix(std::str::from_utf8(digits)?,16)?;
                bytes.push(value); i += 3;
            } else { bytes.push(raw[i]); i += 1; }
        }
        use std::os::unix::ffi::OsStringExt;
        return Ok(PathBuf::from(std::ffi::OsString::from_vec(bytes)));
    }
    if let Some(rest) = input.strip_prefix("~/") { return Ok(home().join(rest)); }
    Ok(PathBuf::from(input))
}
fn avatar_extension(bytes: &[u8]) -> Option<&'static str> {
    if bytes.starts_with(b"\x89PNG\r\n\x1a\n") { Some("png") }
    else if bytes.starts_with(b"\xff\xd8\xff") { Some("jpg") }
    else if bytes.starts_with(b"RIFF") && bytes.get(8..12)==Some(&b"WEBP"[..]) { Some("webp") }
    else { None }
}
fn avatar_save(filename: &str) -> Result<()> {
    let source = decode_file_path(filename)?;
    let metadata = fs::metadata(&source)?;
    if !metadata.is_file() || metadata.len()==0 || metadata.len()>12*1024*1024 { return Err("Image not found, empty, or over 12 MB.".into()); }
    use std::io::Read;
    let mut bytes = Vec::new();
    fs::File::open(source)?.take(12*1024*1024+1).read_to_end(&mut bytes)?;
    if bytes.len()>12*1024*1024 { return Err("Image over 12 MB".into()); }
    let extension = avatar_extension(&bytes).ok_or("Choose a PNG, JPEG or WebP image.")?;
    let dir = xdg("XDG_DATA_HOME",".local/share").join("deyra-shell");
    let destination = dir.join(format!("avatar.{extension}"));
    let pointer = config().join("avatar-path");
    regular_path(&destination)?; regular_path(&pointer)?;
    atomic_write(&destination,&bytes,0o600)?;
    atomic_write(&pointer,format!("{}\n",destination.display()).as_bytes(),0o600)?;
    println!("Avatar updated");
    Ok(())
}
fn avatar(args: &[String]) -> Result<()> {
    match args.first().map(String::as_str) {
        Some("get") if args.len()==1 => {
            if let Ok(text)=fs::read_to_string(config().join("avatar-path")) {
                let p=Path::new(text.trim());
                let dir=xdg("XDG_DATA_HOME",".local/share").join("deyra-shell");
                if p.parent()==Some(dir.as_path()) && p.is_file() { println!("{}",p.display()); }
            }
        }
        Some("set") if args.len()==2 => avatar_save(&args[1])?,
        Some("pick") if args.len()==1 => {
            let result = match Command::new("zenity").args(["--file-selection","--title=Choose lock screen avatar"]).output() {
                Ok(o)=>o,
                Err(e) if e.kind()==io::ErrorKind::NotFound => Command::new("kdialog").arg("--getopenfilename").arg(home()).arg("Images (*.png *.jpg *.jpeg *.webp)").output()?,
                Err(e)=>return Err(e.into())
            };
            if result.status.success() {
                let text=String::from_utf8(result.stdout)?;
                if !text.trim().is_empty() {
                    avatar_save(text.trim())?;
                    let _=Command::new("notify-send").args(["DEYRA","Lock screen avatar updated."]).status();
                }
            }
        }
        _ => return Err("Usage: deyra-avatar get | set FILE | pick".into())
    }
    Ok(())
}
fn main() {
    let args: Vec<String> = env::args().skip(1).collect();
    let result = match args.first().map(String::as_str) {
        Some("stats") => stats(args.get(1).is_some_and(|s| s=="--once")),
        Some("layout") => layouts(args.get(1).is_some_and(|s| s=="--stdin")),
        Some("settings") => bar_settings(&args[1..]),
        Some("avatar") => avatar(&args[1..]),
        _ => Err("Usage: deyra-core stats | layout | settings | avatar".into())
    };
    if let Err(e) = result {
        if e.downcast_ref::<io::Error>().is_some_and(|e| e.kind()==io::ErrorKind::BrokenPipe) { return; }
        eprintln!("deyra-core: {e}");
        std::process::exit(1);
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test] fn brightness_migration_preserves_selection() {
        let mut data = json!({"modules-right":["cpu","pulseaudio"]});
        assert!(add_brightness_module(&mut data));
        assert_eq!(data["modules-right"], json!(["cpu","pulseaudio","brightness"]));
        data["modules-right"] = json!(["cpu","pulseaudio"]);
        assert!(!add_brightness_module(&mut data));
        assert_eq!(data["modules-right"], json!(["cpu","pulseaudio"]));
    }
    #[test] fn cpu_delta() { assert_eq!(cpu_percent((100,50),(200,75)),75); }
    #[test] fn flags_and_unknowns() { assert_eq!(flag("UA"),"🇺🇦"); assert_eq!(flag("US"),"🇺🇸"); assert_eq!(flag(""),"⌨"); }
    #[test] fn catalog_and_switches() {
        let mut entries=Catalog::new();
        catalog_xml(r#"<!DOCTYPE xkbConfigRegistry SYSTEM "xkb.dtd"><xkbConfigRegistry><layoutList><layout><configItem><name>dk</name><description>Danish</description></configItem></layout></layoutList></xkbConfigRegistry>"#,&mut entries);
        let input=concat!("{\"KeyboardLayoutsChanged\":{\"keyboard_layouts\":{\"names\":[\"Danish\",\"Russian\"],\"current_idx\":0}}}\n",
            "{\"KeyboardLayoutSwitched\":{\"idx\":1}}\n","{\"KeyboardLayoutSwitched\":{\"idx\":1}}\n");
        let mut events=vec![];
        layout_stream(input.as_bytes(),&entries,|v| {events.push(v.clone()); Ok(())}).unwrap();
        assert_eq!(events.len(),2); assert_eq!(events[0]["flag"],"🇩🇰"); assert_eq!(events[1]["flag"],"🇷🇺");
    }
    #[test] fn image_formats() { assert_eq!(avatar_extension(b"\x89PNG\r\n\x1a\n"),Some("png")); assert_eq!(avatar_extension(b"invalid"),None); }
    #[test] fn file_url() { assert_eq!(decode_file_path("file:///tmp/a%20b.png").unwrap(),PathBuf::from("/tmp/a b.png")); }
}
