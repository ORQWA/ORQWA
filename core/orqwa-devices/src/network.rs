//! Finding trainers with Direct Connect on the local network by mDNS (R344, ADR 0050).
//!
//! Not on Android yet: it only lets multicast through while an app holds a lock on it.

use std::time::Duration;

use crate::direct_connect::Address;
use crate::handle::DeviceError;

/// Tells the identifiers of trainers on the network from those of the Bluetooth stacks.
const ID_PREFIX: &str = "network:";

/// A trainer found on the local network.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct NetworkTrainer {
    /// Announced name.
    pub name: String,
    id: String,
    pub(crate) address: Address,
}

impl NetworkTrainer {
    /// The trainer called `name` at `address`; `unique` tells it from all others, such as its
    /// MAC address.
    #[must_use]
    pub fn new(name: String, unique: &str, address: Address) -> Self {
        Self {
            name,
            id: format!("{ID_PREFIX}{unique}"),
            address,
        }
    }

    /// An identifier that stays when the trainer's address changes, and is the same on every
    /// computer.
    #[must_use]
    pub fn id(&self) -> &str {
        &self.id
    }
}

/// Whether `id` is a [`NetworkTrainer`]'s, rather than a Bluetooth device's.
#[must_use]
pub fn is_network_id(id: &str) -> bool {
    id.starts_with(ID_PREFIX)
}

/// Looks for trainers on the local network for `duration`.
///
/// # Errors
/// [`DeviceError::Discovery`] if the network cannot be searched.
pub async fn discover(duration: Duration) -> Result<Vec<NetworkTrainer>, DeviceError> {
    browse(duration, |_| false).await
}

/// Looks for the trainer known as `id`, for at most `duration`: its address may have changed.
pub(crate) async fn look_up(
    id: &str,
    duration: Duration,
) -> Result<Option<NetworkTrainer>, DeviceError> {
    let found = browse(duration, |trainer| trainer.id == id).await?;
    Ok(found.into_iter().find(|trainer| trainer.id == id))
}

#[cfg(target_os = "android")]
#[allow(clippy::unused_async)] // as on the other platforms
async fn browse(
    _duration: Duration,
    _enough: impl Fn(&NetworkTrainer) -> bool,
) -> Result<Vec<NetworkTrainer>, DeviceError> {
    Ok(Vec::new())
}

#[cfg(not(target_os = "android"))]
use mdns::browse;

#[cfg(not(target_os = "android"))]
mod mdns {
    use mdns_sd::{ResolvedService, ServiceDaemon, ServiceEvent, instance_name_unescaped};
    use tokio::time::{Instant, timeout_at};
    use tracing::debug;

    use super::{Address, DeviceError, Duration, NetworkTrainer};
    use crate::ftms;

    const SERVICE: &str = "_wahoo-fitness-tnp._tcp.local.";

    impl From<mdns_sd::Error> for DeviceError {
        fn from(error: mdns_sd::Error) -> Self {
            Self::Discovery(error.to_string())
        }
    }

    /// Stops the search's thread and closes its sockets, also when the search is cancelled.
    struct Search(ServiceDaemon);

    impl Drop for Search {
        fn drop(&mut self) {
            if let Err(error) = self.0.shutdown() {
                debug!(%error, "cannot stop the network search");
            }
        }
    }

    /// The trainers that announce themselves within `duration`, or until one is `enough`.
    pub(super) async fn browse(
        duration: Duration,
        enough: impl Fn(&NetworkTrainer) -> bool,
    ) -> Result<Vec<NetworkTrainer>, DeviceError> {
        let deadline = Instant::now() + duration;
        let search = Search(ServiceDaemon::new()?);
        let events = search.0.browse(SERVICE)?;
        let mut trainers: Vec<NetworkTrainer> = Vec::new();
        while let Ok(Ok(event)) = timeout_at(deadline, events.recv_async()).await {
            let ServiceEvent::ServiceResolved(service) = event else {
                continue;
            };
            let Some(trainer) = trainer(&service) else {
                continue;
            };
            // Told again when more of its addresses are known.
            trainers.retain(|known| known.id != trainer.id);
            let done = enough(&trainer);
            trainers.push(trainer);
            if done {
                break;
            }
        }
        trainers.sort_by(|a, b| a.name.cmp(&b.name));
        Ok(trainers)
    }

    /// The trainer a service is, unless it says that it offers no FTMS or has no address yet.
    pub(super) fn trainer(service: &ResolvedService) -> Option<NetworkTrainer> {
        let text = |key| service.txt_properties.get_property_val_str(key);
        let ftms = format!("0x{:04X}", ftms::SERVICE);
        if let Some(services) = text("ble-service-uuids")
            && !services
                .split(',')
                .any(|s| s.trim().eq_ignore_ascii_case(&ftms))
        {
            return None;
        }
        // A link-local IPv6 address needs its interface told as well; home networks have IPv4.
        let ip = service
            .addresses
            .iter()
            .filter(|ip| ip.is_ipv4())
            .map(mdns_sd::ScopedIp::to_ip_addr)
            .min()?;
        let name = service
            .fullname
            .strip_suffix(SERVICE)
            .map_or(service.fullname.as_str(), |name| name.trim_end_matches('.'));
        let name = instance_name_unescaped(name);
        let unique = text("mac-address").unwrap_or(&name);
        let address = Address::new(ip, service.port);
        Some(NetworkTrainer::new(name.clone(), unique, address))
    }
}

#[cfg(all(test, not(target_os = "android")))]
mod tests {
    use mdns_sd::{ServiceDaemon, ServiceInfo};

    use super::*;

    fn service(ip: &str, text: &[(&str, &str)]) -> ServiceInfo {
        ServiceInfo::new(
            "_wahoo-fitness-tnp._tcp.local.",
            "KICKR CORE A77D",
            "KICKR-CORE-A77D.local.",
            ip,
            36866,
            text,
        )
        .unwrap()
    }

    fn trainer(ip: &str, text: &[(&str, &str)]) -> Option<NetworkTrainer> {
        mdns::trainer(&service(ip, text).as_resolved_service())
    }

    #[test]
    fn a_kickr_is_found_by_what_it_announces() {
        let kickr = trainer(
            "192.168.1.20",
            &[
                ("ble-service-uuids", "0x1818,0x1826,0xFC82"),
                ("mac-address", "00-11-22-33-44-55"),
            ],
        )
        .unwrap();
        assert_eq!(kickr.name, "KICKR CORE A77D");
        assert_eq!(kickr.address.to_string(), "192.168.1.20:36866");
        assert!(is_network_id(kickr.id()));
    }

    #[test]
    fn a_trainer_is_the_same_one_at_a_new_address() {
        let text = [("mac-address", "00-11-22-33-44-55")];
        let before = trainer("192.168.1.20", &text).unwrap();
        let after = trainer("192.168.1.77", &text).unwrap();
        assert_eq!(before.id(), after.id());
        assert_ne!(before.address, after.address);
    }

    #[test]
    fn devices_without_ftms_or_an_address_are_no_trainers() {
        let treadmill = [("ble-service-uuids", "0x1814")];
        assert_eq!(trainer("192.168.1.20", &treadmill), None);
        assert_eq!(trainer("", &[]), None);
    }

    #[test]
    fn bluetooth_identifiers_are_not_the_networks() {
        assert!(!is_network_id("PeripheralId(AA:BB:CC:DD:EE:FF)"));
    }

    #[tokio::test]
    #[ignore = "needs a network that carries multicast"]
    async fn an_announced_trainer_is_discovered_and_looked_up() {
        let announcer = ServiceDaemon::new().unwrap();
        // Wahoo's service name is longer than the 15 characters RFC 6763 allows one to announce.
        announcer.set_service_name_len_max(30).unwrap();
        let text = [("mac-address", "00-11-22-33-44-55")];
        announcer
            .register(service("", &text).enable_addr_auto())
            .unwrap();
        let found = discover(Duration::from_secs(5)).await.unwrap();
        assert_eq!(found.len(), 1, "{found:?}");
        let again = look_up(found[0].id(), Duration::from_secs(5))
            .await
            .unwrap();
        // Not its address: this computer announces one for each of its networks.
        assert_eq!(again.unwrap().id(), found[0].id());
        announcer.shutdown().unwrap();
    }
}
