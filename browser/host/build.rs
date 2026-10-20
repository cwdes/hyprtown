fn main() {
    // libcef.so and its resources sit beside the executable.
    println!("cargo:rustc-link-arg-bins=-Wl,-rpath,$ORIGIN");
}
