// Compiles the Slint UI and, for Windows, embeds the icon and version info in the .exe.

fn main() {
    // Debug builds (and tests) carry element info so UI tests can find and click
    // elements; release builds don't.
    let debug = std::env::var("PROFILE").as_deref() == Ok("debug");
    let config = slint_build::CompilerConfiguration::new()
        .with_style("fluent-dark".into())
        .with_debug_info(debug);
    slint_build::compile_with_config("ui/main.slint", config).expect("Slint UI failed to compile");

    if std::env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("windows") {
        let mut res = winresource::WindowsResource::new();
        res.set_icon("ui/assets/icon.ico")
            .set("ProductName", "wow-addons AddonUpdater")
            .set("FileDescription", "Instalador de addons de wow-addons")
            .set("CompanyName", "wow-addons");
        if let Err(e) = res.compile() {
            panic!("could not embed the Windows resources: {e}");
        }
    }
    println!("cargo:rerun-if-changed=ui");
}
