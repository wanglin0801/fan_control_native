//! Privileged helper binary (`fan-control-helper`).
//!
//! Commands:
//!   daemon                 run as a root daemon serving a UNIX socket
//!   setfan <fanId> <rpm>   one-shot manual speed write
//!   setauto <fanId>        one-shot return to automatic control
//!
//! The daemon accepts newline-terminated `setfan <id> <rpm>` /
//! `setauto <id>` commands and replies `OK` or `FAIL`.

use std::io::{BufRead, BufReader, Write};
use std::os::unix::net::{UnixListener, UnixStream};

use fan_control::smc::Smc;

pub const SOCKET_PATH: &str = "/tmp/com.fancontrol.smc.sock";

fn handle_line(smc: &mut Smc, line: &str) -> &'static str {
    let line = line.trim();
    let mut parts = line.split_whitespace();
    let mut response = "FAIL";
    match (parts.next(), parts.next(), parts.next(), parts.next()) {
        (Some("setfan"), Some(id), Some(rpm), None) => {
            if let (Ok(id), Ok(rpm)) = (id.parse::<usize>(), rpm.parse::<f32>()) {
                if smc.set_fan_speed(id, rpm) {
                    response = "OK";
                }
            }
        }
        (Some("setauto"), Some(id), None, None) => {
            if let Ok(id) = id.parse::<usize>() {
                if smc.set_fan_auto(id) {
                    response = "OK";
                }
            }
        }
        _ => {}
    }
    response
}

fn handle_client(smc: &mut Smc, stream: UnixStream) {
    let mut reader = BufReader::new(match stream.try_clone() {
        Ok(s) => s,
        Err(_) => return,
    });
    let mut line = String::new();
    if reader.read_line(&mut line).is_ok() && !line.is_empty() {
        let response = handle_line(smc, &line);
        let mut stream = reader.into_inner();
        let _ = stream.write_all(format!("{response}\n").as_bytes());
        let _ = stream.flush();
    }
}

fn run_daemon() -> ! {
    let mut smc = Smc::new();
    let _ = std::fs::remove_file(SOCKET_PATH);
    let listener = match UnixListener::bind(SOCKET_PATH) {
        Ok(l) => l,
        Err(err) => {
            eprintln!("Error: failed to bind socket: {err}");
            std::process::exit(1);
        }
    };
    // Allow any user to connect.
    {
        use std::os::unix::fs::PermissionsExt;
        let _ = std::fs::set_permissions(SOCKET_PATH, std::fs::Permissions::from_mode(0o666));
    }
    eprintln!("[SMC Daemon] Listening on {SOCKET_PATH}");

    for stream in listener.incoming() {
        match stream {
            Ok(stream) => handle_client(&mut smc, stream),
            Err(err) => eprintln!("[SMC Daemon] accept failed: {err}"),
        }
    }
    unreachable!("listener.incoming() never returns None");
}

fn usage() -> ! {
    eprintln!("Usage: fan-control-helper <command> [args]");
    eprintln!("Commands:");
    eprintln!("  daemon                 Run as background daemon (socket server)");
    eprintln!("  setfan <fanId> <rpm>   Set fan speed (RPM)");
    eprintln!("  setauto <fanId>        Set fan to auto mode");
    std::process::exit(1);
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    if args.len() < 2 {
        usage();
    }
    match args[1].as_str() {
        "daemon" => run_daemon(),
        "setfan" => {
            let (Some(id), Some(rpm)) = (args.get(2), args.get(3)) else {
                eprintln!(
                    "Error: invalid arguments. Usage: fan-control-helper setfan <fanId> <rpm>"
                );
                std::process::exit(1);
            };
            let (Ok(id), Ok(rpm)) = (id.parse::<usize>(), rpm.parse::<f32>()) else {
                eprintln!(
                    "Error: invalid arguments. Usage: fan-control-helper setfan <fanId> <rpm>"
                );
                std::process::exit(1);
            };
            let mut smc = Smc::new();
            let ok = smc.set_fan_speed(id, rpm);
            smc.close();
            println!("{}", if ok { "OK" } else { "FAIL" });
            std::process::exit(if ok { 0 } else { 1 });
        }
        "setauto" => {
            let Some(id) = args.get(2) else {
                eprintln!("Error: invalid arguments. Usage: fan-control-helper setauto <fanId>");
                std::process::exit(1);
            };
            let Ok(id) = id.parse::<usize>() else {
                eprintln!("Error: invalid arguments. Usage: fan-control-helper setauto <fanId>");
                std::process::exit(1);
            };
            let mut smc = Smc::new();
            let ok = smc.set_fan_auto(id);
            smc.close();
            println!("{}", if ok { "OK" } else { "FAIL" });
            std::process::exit(if ok { 0 } else { 1 });
        }
        other => {
            eprintln!("Unknown command: {other}");
            usage();
        }
    }
}
