//! Bộ máy gõ pinyin → chữ Hán cho người Việt. Không phụ thuộc hệ điều hành,
//! không dùng mạng, không có thư viện ngoài.

mod check;
mod dict;
mod engine;
mod lang;
mod memory;
pub mod pinyin;
pub mod rotrix;
mod session;
mod style;
mod telex;

pub use check::{sentences, Change, Check};
pub use dict::{Dict, DictError, Entry, SEED};
pub use engine::{Candidate, Engine, Kind, Options};
pub use lang::{strip_vietnamese, Tip, Word};
pub use session::Session;
pub use style::{keeps_meaning, restyle, Style};
pub use telex::Telex;
