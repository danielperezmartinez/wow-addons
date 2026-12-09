//! The error type of the core: every failure the UI is expected to show to the
//! user (the C# app caught these as "expected" exceptions). The messages are in
//! Spanish because the user reads them.

use std::fmt;
use std::io;

pub type Result<T> = std::result::Result<T, Error>;

#[derive(Debug)]
pub enum Error {
    /// File system error (C#: IOException, UnauthorizedAccessException).
    Io(io::Error),
    /// Bad addon name or bad .zip (C#: InvalidDataException).
    InvalidData(String),
    /// Bad JSON in versions.json, app.json or the settings (C#: FormatException).
    Format(String),
    /// The server answered with an error status (C#: HttpRequestException).
    Http { what: String, status: u16 },
    /// The connection failed before an answer (C#: HttpRequestException).
    Network(String),
    /// The request took longer than the timeout (C#: TaskCanceledException).
    Timeout,
    /// A downloaded file does not match its published SHA-256 (new in the Rust app).
    Checksum { file: String },
}

impl fmt::Display for Error {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Error::Io(e) => write!(f, "{e}"),
            Error::InvalidData(m) | Error::Format(m) | Error::Network(m) => f.write_str(m),
            Error::Http { what, status } => {
                let hint = if *status == 404 {
                    " (¿se está publicando la release en este momento? prueba en un minuto)"
                } else {
                    ""
                };
                write!(f, "No se pudo descargar {what}: HTTP {status}{hint}")
            }
            Error::Timeout => f.write_str("tiempo de espera agotado"),
            Error::Checksum { file } => write!(
                f,
                "{file} no coincide con la suma SHA-256 publicada: se ha borrado la descarga"
            ),
        }
    }
}

impl std::error::Error for Error {
    fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
        match self {
            Error::Io(e) => Some(e),
            _ => None,
        }
    }
}

impl From<io::Error> for Error {
    fn from(e: io::Error) -> Self {
        if e.kind() == io::ErrorKind::TimedOut {
            Error::Timeout
        } else {
            Error::Io(e)
        }
    }
}
