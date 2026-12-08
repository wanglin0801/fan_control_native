//! Library crate shared by the GUI binary (`FanControl`) and the privileged
//! helper binary (`fan-control-helper`).

pub mod control;
pub mod hw;
pub mod l10n;
pub mod prefs;
pub mod sim;
pub mod smc;
pub mod ui;
pub mod worker;
