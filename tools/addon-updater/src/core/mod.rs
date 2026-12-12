//! Logic without UI: reading the game folder, the release and the SavedVariables.
//! Everything here is tested with `cargo test` on Linux.

pub mod error;
pub mod error_export;
pub mod external;
pub mod game_paths;
pub mod installer;
pub mod lua_reader;
pub mod release;
pub mod toc;
pub mod versions;

#[cfg(test)]
pub(crate) mod test_util;

pub use error::{Error, Result};
