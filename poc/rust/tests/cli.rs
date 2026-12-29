use std::process::Command;

#[test]
fn golden_and_benchmark() {
    let binary = env!("CARGO_BIN_EXE_damas-rust-poc");
    let output = Command::new(binary).output().unwrap();
    assert!(output.status.success());
    assert_eq!(
        String::from_utf8(output.stdout)
            .unwrap()
            .lines()
            .collect::<Vec<_>>(),
        [
            "opening-english:10:13:0:31:134",
            "opening-spanish:10:13:0:31:134",
            "forced-capture:9:27:2:99999:1",
            "flying-king:18:31:1:99997:13",
            "promotion:27:30:0:99999:2",
            "stalemate:8:17:1:0:1",
            "draw-clock:18:21:0:0:0",
        ]
    );
    let bench = Command::new(binary)
        .args(["--bench", "1"])
        .output()
        .unwrap();
    assert!(bench.status.success());
    assert_eq!(
        String::from_utf8(bench.stdout).unwrap().trim(),
        "BENCH:3573"
    );
}
