use crate::config::Config;
use crate::transport::lan::{is_lan_address, PeerSet};
use anyhow::{Context, Result};
use mdns_sd::{IfKind, ServiceDaemon, ServiceEvent, ServiceInfo};
use std::net::{IpAddr, SocketAddr};

pub(crate) const SERVICE_TYPE: &str = "_oligarchy-p2p._tcp.local.";

pub(crate) struct Discovery {
    daemon: ServiceDaemon,
}

impl Drop for Discovery {
    fn drop(&mut self) {
        let _ = self.daemon.shutdown();
    }
}

pub(crate) fn start(cfg: &Config, peers: PeerSet) -> Result<Option<Discovery>> {
    if !cfg.mdns {
        return Ok(None);
    }

    let daemon = ServiceDaemon::new().context("starting the mDNS daemon")?;
    daemon
        .disable_interface(IfKind::All)
        .context("restricting mDNS interfaces")?;
    for name in &cfg.mdns_interfaces {
        if let Err(e) = daemon.enable_interface(name.as_str()) {
            tracing::warn!(interface = %name, error = %e, "cannot use interface for mDNS");
        }
    }

    if cfg.peer_listen.is_some() {
        let properties: [(&str, &str); 0] = [];
        let info = ServiceInfo::new(
            SERVICE_TYPE,
            &cfg.mdns_instance,
            &cfg.mdns_host,
            (),
            cfg.peer_port,
            &properties[..],
        )
        .context("building the mDNS service record")?
        .enable_addr_auto();
        daemon
            .register(info)
            .context("registering the mDNS service")?;
        tracing::info!(
            service = SERVICE_TYPE,
            instance = %cfg.mdns_instance,
            port = cfg.peer_port,
            "advertising the peer surface over mDNS"
        );
    }

    if cfg.transport != "none" {
        let receiver = daemon
            .browse(SERVICE_TYPE)
            .context("browsing for mDNS peers")?;
        let own_host = cfg.mdns_host.to_ascii_lowercase();
        std::thread::Builder::new()
            .name("p2p-mdns-browse".into())
            .spawn(move || {
                while let Ok(event) = receiver.recv() {
                    match event {
                        ServiceEvent::ServiceResolved(service) => {
                            if service.host.eq_ignore_ascii_case(&own_host) {
                                continue;
                            }
                            let addrs = lan_peer_addrs(
                                service.port,
                                service.addresses.iter().map(|a| a.to_ip_addr()),
                            );
                            let n = peers.replace(&service.fullname, addrs);
                            tracing::info!(
                                service = %service.fullname,
                                peers = n,
                                "mDNS peer set updated"
                            );
                        }
                        ServiceEvent::ServiceRemoved(_, fullname) => {
                            if peers.remove(&fullname) {
                                tracing::info!(service = %fullname, "mDNS peer removed");
                            }
                        }
                        _ => {}
                    }
                }
            })
            .context("spawning the mDNS browse thread")?;
    }

    Ok(Some(Discovery { daemon }))
}

fn lan_peer_addrs(port: u16, ips: impl IntoIterator<Item = IpAddr>) -> Vec<SocketAddr> {
    let mut addrs: Vec<SocketAddr> = ips
        .into_iter()
        .filter(is_lan_address)
        .map(|ip| SocketAddr::new(ip, port))
        .collect();
    addrs.sort();
    addrs.dedup();
    addrs
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_lan_addresses_become_peers() {
        let addrs = lan_peer_addrs(
            5112,
            [
                "192.168.1.20".parse().unwrap(),
                "8.8.8.8".parse().unwrap(),
                "127.0.0.1".parse().unwrap(),
                "127.0.0.1".parse().unwrap(),
            ],
        );
        assert_eq!(
            addrs,
            vec![
                "127.0.0.1:5112".parse().unwrap(),
                "192.168.1.20:5112".parse().unwrap(),
            ]
        );
    }
}
