//! Trainers on the local network (R343, ADR 0050): Wahoo's Direct Connect, which carries
//! Bluetooth's services and characteristics over TCP. FTMS and the heart rate of a strap paired
//! with the trainer (KICKR Bridge) are read and controlled exactly as over Bluetooth.

use std::collections::VecDeque;
use std::fmt;
use std::net::IpAddr;
use std::str::FromStr;
use std::time::Duration;

use orqwa_domain::telemetry::{Telemetry, TrainerControl};
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::TcpStream;
use tokio::time::{Instant, sleep, timeout, timeout_at};
use tracing::{debug, info, warn};

use crate::ftms::{self, ControlResult, ResistanceRange};
use crate::handle::{DeviceError, DeviceEvent, DeviceHandle, DriverChannels};
use crate::heart_rate;
use crate::network::{self, NetworkTrainer};
use crate::trainer::TrainerDriver;

/// The TCP port trainers listen on.
pub const PORT: u16 = 36866;

const VERSION: u8 = 1;
/// Version, message, sequence number, response code and the payload's length.
const HEADER: usize = 6;

const DISCOVER_SERVICES: u8 = 0x01;
const READ: u8 = 0x03;
const WRITE: u8 = 0x04;
const ENABLE_NOTIFICATIONS: u8 = 0x05;
const NOTIFICATION: u8 = 0x06;

const RECONNECT_DELAY: Duration = Duration::from_secs(2);
/// How long a dropped trainer is looked for before its last address is tried again.
const LOOK_UP: Duration = Duration::from_secs(5);
const CONNECT_TIMEOUT: Duration = Duration::from_secs(10);
const ANSWER_TIMEOUT: Duration = Duration::from_secs(5);
/// A trainer reports about once a second even when nobody pedals. TCP alone would take minutes
/// to notice one that lost its power or its Wi-Fi.
const SILENCE_TIMEOUT: Duration = Duration::from_secs(10);

/// Why a trainer's messages could not be used.
#[derive(Debug, Clone, Copy, PartialEq, Eq, thiserror::Error)]
pub enum ProtocolError {
    /// The device speaks another version of the protocol, or something else altogether.
    #[error("unknown protocol version {0}")]
    Version(u8),
    /// The trainer refused a request, with this response code.
    #[error("request {request:#04x} refused with code {code}")]
    Refused {
        /// The request's message number.
        request: u8,
        /// The trainer's response code.
        code: u8,
    },
    /// Nothing came from the trainer any more, not even that nobody pedals.
    #[error("the trainer went silent")]
    Silent,
    /// An answer lacks the characteristic it is about.
    #[error("answer too short")]
    TooShort,
}

/// Where a trainer is on the network: a name or IP address, and a port.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Address {
    host: String,
    port: u16,
}

/// The text is no `host` or `host:port`.
#[derive(Debug, Clone, PartialEq, Eq, thiserror::Error)]
#[error("{0:?} is not an address such as 192.168.1.20 or kickr.local:36866")]
pub struct InvalidAddress(String);

impl Address {
    #[cfg_attr(target_os = "android", allow(dead_code))] // no discovery there yet
    pub(crate) fn new(ip: IpAddr, port: u16) -> Self {
        Self {
            host: ip.to_string(),
            port,
        }
    }
}

impl FromStr for Address {
    type Err = InvalidAddress;

    /// Reads `host` or `host:port`, with [`PORT`] if none is given.
    fn from_str(text: &str) -> Result<Self, Self::Err> {
        let invalid = || InvalidAddress(text.to_owned());
        let (host, port) = match text.split_once(':') {
            Some((host, port)) => (host, port.parse().map_err(|_| invalid())?),
            None => (text, PORT),
        };
        if host.is_empty() || host.contains(char::is_whitespace) || port == 0 {
            return Err(invalid());
        }
        Ok(Self {
            host: host.to_owned(),
            port,
        })
    }
}

impl fmt::Display for Address {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{}:{}", self.host, self.port)
    }
}

/// Connects the trainer at `address` and keeps it connected until the handle is dropped.
///
/// With `strap`, the heart rate of a strap paired with the trainer is reported too; leave it
/// out when the rider's own strap is connected, whose heart rate is the one to use.
///
/// Must be called within a Tokio runtime.
#[must_use]
pub fn connect(address: Address, strap: bool) -> DeviceHandle {
    spawn(address.to_string(), None, address, strap, SILENCE_TIMEOUT)
}

/// Connects a trainer found on the network and keeps it connected until the handle is dropped,
/// also when its address changes; `strap` as for [`connect`].
///
/// Must be called within a Tokio runtime.
#[must_use]
pub fn connect_found(trainer: NetworkTrainer, strap: bool) -> DeviceHandle {
    let id = Some(trainer.id().to_owned());
    spawn(trainer.name, id, trainer.address, strap, SILENCE_TIMEOUT)
}

fn spawn(
    name: String,
    id: Option<String>,
    address: Address,
    strap: bool,
    silence: Duration,
) -> DeviceHandle {
    DeviceHandle::spawn(name, true, move |channels| {
        Driver {
            id,
            address,
            strap,
            silence,
            channels,
            last_control: None,
        }
        .run()
    })
}

/// A Bluetooth UUID in the byte order the protocol sends it.
type Uuid = [u8; 16];

/// The full form of one of Bluetooth's 16-bit UUIDs.
const fn uuid(short: u16) -> Uuid {
    let [high, low] = short.to_be_bytes();
    [
        0, 0, high, low, 0, 0, 0x10, 0, 0x80, 0, 0, 0x80, 0x5f, 0x9b, 0x34, 0xfb,
    ]
}

#[derive(Debug, Clone, PartialEq, Eq)]
struct Message {
    kind: u8,
    sequence: u8,
    code: u8,
    payload: Vec<u8>,
}

impl Message {
    fn encode(&self) -> Vec<u8> {
        let length = u16::try_from(self.payload.len()).expect("payloads are a few bytes");
        let mut bytes = vec![VERSION, self.kind, self.sequence, self.code];
        bytes.extend(length.to_be_bytes());
        bytes.extend(&self.payload);
        bytes
    }

    /// Takes the first message out of `buffer`; `None` until all of it has arrived.
    fn take(buffer: &mut Vec<u8>) -> Result<Option<Self>, ProtocolError> {
        if let Some(&version) = buffer.first()
            && version != VERSION
        {
            return Err(ProtocolError::Version(version));
        }
        let Some(&[_, kind, sequence, code, high, low]) = buffer.first_chunk::<HEADER>() else {
            return Ok(None);
        };
        let end = HEADER + usize::from(u16::from_be_bytes([high, low]));
        if buffer.len() < end {
            return Ok(None);
        }
        let payload = buffer[HEADER..end].to_vec();
        buffer.drain(..end);
        Ok(Some(Self {
            kind,
            sequence,
            code,
            payload,
        }))
    }

    /// The characteristic the message is about, and its value.
    fn value(&self) -> Result<(Uuid, &[u8]), ProtocolError> {
        let (uuid, value) = self
            .payload
            .split_first_chunk::<16>()
            .ok_or(ProtocolError::TooShort)?;
        Ok((*uuid, value))
    }
}

struct Connection {
    stream: TcpStream,
    /// What has arrived of messages not yet complete.
    buffer: Vec<u8>,
    /// Notifications that arrived while waiting for an answer.
    waiting: VecDeque<Message>,
    sequence: u8,
}

impl Connection {
    async fn open(address: &Address) -> Result<Self, DeviceError> {
        let stream = timeout(
            CONNECT_TIMEOUT,
            TcpStream::connect((address.host.as_str(), address.port)),
        )
        .await
        .map_err(|_| DeviceError::Timeout)??;
        // Controls are a few bytes each and should reach the trainer at once.
        stream.set_nodelay(true)?;
        Ok(Self {
            stream,
            buffer: Vec::new(),
            waiting: VecDeque::new(),
            sequence: 0,
        })
    }

    /// The next message off the network. Cancelling it loses nothing: what has arrived stays
    /// in the buffer.
    async fn receive(&mut self) -> Result<Message, DeviceError> {
        loop {
            if let Some(message) = Message::take(&mut self.buffer)? {
                return Ok(message);
            }
            if self.stream.read_buf(&mut self.buffer).await? == 0 {
                return Err(std::io::Error::from(std::io::ErrorKind::UnexpectedEof).into());
            }
        }
    }

    /// The next notification, those that came while waiting for an answer first.
    async fn notification(&mut self) -> Result<Message, DeviceError> {
        if let Some(message) = self.waiting.pop_front() {
            return Ok(message);
        }
        loop {
            let message = self.receive().await?;
            if message.kind == NOTIFICATION {
                return Ok(message);
            }
        }
    }

    /// Sends a request and waits for its answer.
    async fn request(&mut self, kind: u8, payload: Vec<u8>) -> Result<Message, DeviceError> {
        self.sequence = self.sequence.wrapping_add(1);
        let sequence = self.sequence;
        let request = Message {
            kind,
            sequence,
            code: 0,
            payload,
        };
        let deadline = Instant::now() + ANSWER_TIMEOUT;
        let answer = timeout_at(deadline, async {
            self.stream.write_all(&request.encode()).await?;
            loop {
                let message = self.receive().await?;
                if message.kind == NOTIFICATION {
                    self.waiting.push_back(message);
                } else if message.kind == kind && message.sequence == sequence {
                    return Ok::<_, DeviceError>(message);
                }
            }
        })
        .await
        .map_err(|_| DeviceError::Timeout)??;
        if answer.code != 0 {
            return Err(ProtocolError::Refused {
                request: kind,
                code: answer.code,
            }
            .into());
        }
        Ok(answer)
    }

    async fn services(&mut self) -> Result<Vec<Uuid>, DeviceError> {
        let answer = self.request(DISCOVER_SERVICES, Vec::new()).await?;
        let (services, _) = answer.payload.as_chunks::<16>();
        Ok(services.to_vec())
    }

    async fn read(&mut self, characteristic: u16) -> Result<Vec<u8>, DeviceError> {
        let answer = self.request(READ, uuid(characteristic).to_vec()).await?;
        Ok(answer.value()?.1.to_vec())
    }

    async fn write(&mut self, characteristic: u16, value: &[u8]) -> Result<(), DeviceError> {
        let payload = [&uuid(characteristic), value].concat();
        self.request(WRITE, payload).await.map(drop)
    }

    async fn subscribe(&mut self, characteristic: u16) -> Result<(), DeviceError> {
        let payload = [&uuid(characteristic)[..], &[1]].concat();
        self.request(ENABLE_NOTIFICATIONS, payload).await.map(drop)
    }
}

struct Driver {
    /// A trainer found by a search is looked up by this after a drop.
    id: Option<String>,
    address: Address,
    strap: bool,
    silence: Duration,
    channels: DriverChannels,
    last_control: Option<TrainerControl>,
}

impl Driver {
    /// Connects, and again after every drop, until the handle goes away.
    async fn run(mut self) {
        let events = self.channels.events.clone();
        loop {
            let end = tokio::select! {
                end = self.session() => end,
                () = events.closed() => return,
            };
            // The session only ends without an error when the handle was dropped.
            let Err(error) = end else { return };
            warn!(device = %self.address, %error, "connection failed");
            for event in [
                DeviceEvent::Disconnected,
                DeviceEvent::Failed(error.to_string()),
            ] {
                if events.send(event).await.is_err() {
                    return;
                }
            }
            tokio::select! {
                () = sleep(RECONNECT_DELAY) => {}
                () = events.closed() => return,
            }
            tokio::select! {
                () = self.look_up() => {}
                () = events.closed() => return,
            }
        }
    }

    /// Finds the address of a trainer that dropped: its router may have given it another.
    /// Not found, it is tried where it was.
    async fn look_up(&mut self) {
        let Some(id) = &self.id else { return };
        match network::look_up(id, LOOK_UP).await {
            Ok(Some(trainer)) => self.address = trainer.address,
            Ok(None) => debug!(device = %self.address, "not found on the network"),
            Err(error) => debug!(device = %self.address, %error, "cannot look it up"),
        }
    }

    /// One connection, from connecting until it drops or the handle goes away.
    async fn session(&mut self) -> Result<(), DeviceError> {
        info!(device = %self.address, "connecting");
        let mut connection = Connection::open(&self.address).await?;
        let trainer = self.set_up(&mut connection).await?;
        info!(device = %self.address, "connected");
        if self
            .channels
            .events
            .send(DeviceEvent::Connected)
            .await
            .is_err()
        {
            return Ok(());
        }

        // Heart rate comes apart from the trainer's own readings: each event tells both, as one
        // FTMS notification does.
        let mut readings = Telemetry::default();
        let mut silent_at = Instant::now() + self.silence;
        loop {
            tokio::select! {
                message = timeout_at(silent_at, connection.notification()) => {
                    let message = message.map_err(|_| ProtocolError::Silent)??;
                    silent_at = Instant::now() + self.silence;
                    if self.decode(&message, &mut readings)
                        && self
                            .channels
                            .events
                            .send(DeviceEvent::Telemetry(readings))
                            .await
                            .is_err()
                    {
                        return Ok(());
                    }
                }
                control = self.channels.next_control() => {
                    let Some(control) = control else { return Ok(()) };
                    self.last_control = Some(control);
                    self.send_control(&mut connection, &trainer, &control).await?;
                }
            }
        }
    }

    /// Subscribes to what the trainer reports, takes control and restores the last control
    /// after a reconnect.
    async fn set_up(&self, connection: &mut Connection) -> Result<ResistanceRange, DeviceError> {
        let services = connection.services().await?;
        if !services.contains(&uuid(ftms::SERVICE)) {
            return Err(DeviceError::MissingService("FTMS"));
        }
        let mut range = ResistanceRange::default();
        match connection
            .read(ftms::SUPPORTED_RESISTANCE_LEVEL_RANGE)
            .await
        {
            Ok(value) => match ResistanceRange::parse(&value) {
                Ok(parsed) => range = parsed,
                Err(error) => warn!(device = %self.address, %error, "invalid resistance range"),
            },
            Err(DeviceError::Protocol(error)) => {
                debug!(device = %self.address, %error, "no resistance range");
            }
            Err(error) => return Err(error),
        }
        connection.subscribe(ftms::INDOOR_BIKE_DATA).await?;
        connection.subscribe(ftms::CONTROL_POINT).await?;
        if self.strap && services.contains(&uuid(heart_rate::SERVICE)) {
            match connection.subscribe(heart_rate::MEASUREMENT).await {
                Ok(()) => {}
                // The trainer rides as well without its strap.
                Err(DeviceError::Protocol(error)) => {
                    warn!(device = %self.address, %error, "no heart rate from the trainer");
                }
                Err(error) => return Err(error),
            }
        }
        connection
            .write(ftms::CONTROL_POINT, &ftms::request_control())
            .await?;
        connection
            .write(ftms::CONTROL_POINT, &ftms::start_or_resume())
            .await?;
        if let Some(control) = &self.last_control {
            self.send_control(connection, &range, control).await?;
        }
        Ok(range)
    }

    /// Sends a control. One the trainer refuses is not a lost connection: the ride goes on and
    /// the next control follows.
    async fn send_control(
        &self,
        connection: &mut Connection,
        trainer: &impl TrainerDriver,
        control: &TrainerControl,
    ) -> Result<(), DeviceError> {
        for command in trainer.encode_control(control) {
            match connection.write(ftms::CONTROL_POINT, &command).await {
                Err(DeviceError::Protocol(error @ ProtocolError::Refused { .. })) => {
                    warn!(device = %self.address, %error, "control rejected");
                }
                other => other?,
            }
        }
        Ok(())
    }

    /// Takes a notification into the `readings`; returns whether it told any.
    fn decode(&self, message: &Message, readings: &mut Telemetry) -> bool {
        let device = &self.address;
        let Ok((characteristic, value)) = message.value() else {
            warn!(%device, "notification without a characteristic");
            return false;
        };
        if characteristic == uuid(ftms::INDOOR_BIKE_DATA) {
            match ftms::parse_indoor_bike_data(value) {
                Ok(telemetry) => {
                    *readings = Telemetry {
                        heart_rate: telemetry.heart_rate.or(readings.heart_rate),
                        ..telemetry
                    };
                    return true;
                }
                Err(error) => warn!(%device, %error, "invalid indoor bike data"),
            }
        } else if characteristic == uuid(heart_rate::MEASUREMENT) {
            match heart_rate::parse_measurement(value) {
                Ok(rate) => {
                    readings.heart_rate = rate;
                    return true;
                }
                Err(error) => warn!(%device, %error, "invalid heart rate"),
            }
        } else if characteristic == uuid(ftms::CONTROL_POINT)
            && let Some(response) = ftms::parse_control_response(value)
        {
            if response.result == ControlResult::Success {
                debug!(%device, request = response.request, "control accepted");
            } else {
                warn!(%device, request = response.request, result = ?response.result, "control rejected");
            }
        }
        false
    }
}

#[cfg(test)]
mod tests {
    use orqwa_domain::telemetry::SimulationParameters;
    use orqwa_domain::units::{BeatsPerMinute, GradePercent, Rpm, Watts};
    use tokio::net::TcpListener;
    use tokio::sync::mpsc;

    use super::*;

    /// 200 W at 90 rpm and 30 km/h, with the fields a KICKR CORE 2 reports.
    const RIDING: &[u8] = &[0x44, 0x00, 0xB8, 0x0B, 180, 0, 200, 0];
    const TIMEOUT: Duration = Duration::from_secs(20);

    fn message(kind: u8, sequence: u8, payload: Vec<u8>) -> Message {
        Message {
            kind,
            sequence,
            code: 0,
            payload,
        }
    }

    fn notification(characteristic: u16, value: &[u8]) -> Vec<u8> {
        message(NOTIFICATION, 0, [&uuid(characteristic), value].concat()).encode()
    }

    /// A simulated trainer on the network, one connection at a time.
    struct FakeTrainer {
        listener: TcpListener,
        services: Vec<u16>,
        /// The control point command it refuses, by its op code.
        refuses: Option<u8>,
        writes: mpsc::UnboundedSender<Vec<u8>>,
    }

    impl FakeTrainer {
        async fn new(services: &[u16]) -> (Self, Address, mpsc::UnboundedReceiver<Vec<u8>>) {
            let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
            let address = listener.local_addr().unwrap().to_string().parse().unwrap();
            let (writes, written) = mpsc::unbounded_channel();
            let trainer = Self {
                listener,
                services: services.to_vec(),
                refuses: None,
                writes,
            };
            (trainer, address, written)
        }

        /// Accepts a connection and answers its requests until `commands` were written to the
        /// control point.
        async fn serve(&self, commands: usize) -> TcpStream {
            let (mut stream, _) = self.listener.accept().await.unwrap();
            let mut buffer = Vec::new();
            let mut written = 0;
            while written < commands {
                written += usize::from(self.answer(&mut stream, &mut buffer).await);
            }
            stream
        }

        /// Answers one request; returns whether it was a command.
        async fn answer(&self, stream: &mut TcpStream, buffer: &mut Vec<u8>) -> bool {
            let request = loop {
                if let Some(request) = Message::take(buffer).unwrap() {
                    break request;
                }
                assert_ne!(stream.read_buf(buffer).await.unwrap(), 0, "hung up");
            };
            let mut answer = message(request.kind, request.sequence, Vec::new());
            match request.kind {
                DISCOVER_SERVICES => {
                    answer.payload = self.services.iter().flat_map(|s| uuid(*s)).collect();
                }
                READ => {
                    answer.payload.clone_from(&request.payload);
                    answer.payload.extend([0, 0, 100, 0, 1, 0]);
                }
                WRITE => {
                    let (characteristic, value) = request.value().unwrap();
                    assert_eq!(characteristic, uuid(ftms::CONTROL_POINT));
                    if self.refuses == value.first().copied() {
                        answer.code = 6;
                    }
                    self.writes.send(value.to_vec()).unwrap();
                }
                _ => {}
            }
            // A notification in between must not be taken for the answer.
            let mut bytes = notification(ftms::INDOOR_BIKE_DATA, RIDING);
            bytes.extend(answer.encode());
            stream.write_all(&bytes).await.unwrap();
            request.kind == WRITE
        }
    }

    async fn event(handle: &mut DeviceHandle) -> DeviceEvent {
        timeout(TIMEOUT, handle.next_event())
            .await
            .unwrap()
            .unwrap()
    }

    async fn event_where(
        handle: &mut DeviceHandle,
        wanted: impl Fn(&DeviceEvent) -> bool,
    ) -> DeviceEvent {
        loop {
            let event = event(handle).await;
            if wanted(&event) {
                return event;
            }
        }
    }

    fn uphill() -> TrainerControl {
        TrainerControl::Simulation(SimulationParameters {
            grade: GradePercent(5.0),
            ..SimulationParameters::default()
        })
    }

    #[test]
    fn reads_what_a_kickr_core_2_sent() {
        // Captured on 2026-12-28: a heart rate of 80 bpm, then the start of the next message.
        let mut buffer = vec![
            0x01, 0x06, 0x00, 0x00, 0x00, 0x14, 0x00, 0x00, 0x2a, 0x37, 0x00, 0x00, 0x10, 0x00,
            0x80, 0x00, 0x00, 0x80, 0x5f, 0x9b, 0x34, 0xfb, 0x10, 0x50, 0xfe, 0x02, 0x01, 0x06,
        ];
        let message = Message::take(&mut buffer).unwrap().unwrap();
        let (characteristic, value) = message.value().unwrap();
        assert_eq!(message.kind, NOTIFICATION);
        assert_eq!(characteristic, uuid(heart_rate::MEASUREMENT));
        assert_eq!(
            heart_rate::parse_measurement(value).unwrap(),
            Some(BeatsPerMinute(80.0))
        );
        assert_eq!(Message::take(&mut buffer), Ok(None));
        assert_eq!(buffer, [0x01, 0x06]);
    }

    #[test]
    fn another_protocol_is_an_error() {
        let mut buffer = b"HTTP/1.1 400".to_vec();
        assert_eq!(
            Message::take(&mut buffer),
            Err(ProtocolError::Version(b'H'))
        );
    }

    #[test]
    fn addresses_take_the_usual_port_unless_told() {
        let address = |text: &str| text.parse::<Address>().map(|a| a.to_string());
        assert_eq!(address("192.168.1.20").unwrap(), "192.168.1.20:36866");
        assert_eq!(address("kickr.local:4000").unwrap(), "kickr.local:4000");
        for invalid in ["", ":36866", "kickr:", "kickr:port", "my kickr", "kickr:0"] {
            assert!(address(invalid).is_err(), "{invalid:?}");
        }
    }

    #[tokio::test]
    async fn reports_the_trainers_readings_and_its_straps_heart_rate_together() {
        let (trainer, address, mut written) =
            FakeTrainer::new(&[ftms::SERVICE, heart_rate::SERVICE]).await;
        let mut handle = connect(address, true);
        let mut stream = trainer.serve(2).await;
        assert_eq!(event(&mut handle).await, DeviceEvent::Connected);
        assert_eq!(written.recv().await.unwrap(), ftms::request_control());
        assert_eq!(written.recv().await.unwrap(), ftms::start_or_resume());

        let heart = notification(heart_rate::MEASUREMENT, &[0x00, 142]);
        stream.write_all(&heart).await.unwrap();
        let told = event_where(
            &mut handle,
            |event| matches!(event, DeviceEvent::Telemetry(t) if t.heart_rate.is_some()),
        )
        .await;
        let DeviceEvent::Telemetry(told) = told else {
            unreachable!()
        };
        assert_eq!(told.heart_rate, Some(BeatsPerMinute(142.0)));
        assert_eq!(told.power, Some(Watts(200.0)));
        assert_eq!(told.cadence, Some(Rpm(90.0)));

        // The trainer's next readings carry no heart rate of their own, and keep the strap's.
        let riding = notification(ftms::INDOOR_BIKE_DATA, RIDING);
        stream.write_all(&riding).await.unwrap();
        assert_eq!(event(&mut handle).await, DeviceEvent::Telemetry(told));

        // Off the skin, the strap has no heart rate to tell.
        let off = notification(heart_rate::MEASUREMENT, &[0b100, 142]);
        stream.write_all(&off).await.unwrap();
        assert_eq!(
            event(&mut handle).await,
            DeviceEvent::Telemetry(Telemetry {
                heart_rate: None,
                ..told
            })
        );
    }

    #[tokio::test]
    async fn restores_the_grade_when_the_connection_comes_back() {
        let (trainer, address, mut written) = FakeTrainer::new(&[ftms::SERVICE]).await;
        let mut handle = connect(address, true);
        handle.control(uphill()).await.unwrap();
        let grade = ftms::encode_control(&uphill(), ResistanceRange::default());

        drop(trainer.serve(3).await);
        event_where(&mut handle, |e| *e == DeviceEvent::Disconnected).await;
        let _stream = trainer.serve(3).await;
        event_where(&mut handle, |e| *e == DeviceEvent::Connected).await;
        for _ in 0..2 {
            assert_eq!(written.recv().await.unwrap(), ftms::request_control());
            assert_eq!(written.recv().await.unwrap(), ftms::start_or_resume());
            assert_eq!(written.recv().await.unwrap(), grade);
        }
    }

    #[tokio::test]
    async fn a_refused_control_does_not_end_the_connection() {
        let (mut trainer, address, _written) = FakeTrainer::new(&[ftms::SERVICE]).await;
        trainer.refuses = ftms::encode_control(&uphill(), ResistanceRange::default())
            .first()
            .copied();
        let mut handle = connect(address, true);
        handle.control(uphill()).await.unwrap();
        let mut stream = trainer.serve(3).await;
        assert_eq!(event(&mut handle).await, DeviceEvent::Connected);
        let power = notification(ftms::INDOOR_BIKE_DATA, &[0x41, 0x00, 77, 0]);
        stream.write_all(&power).await.unwrap();
        let next = event_where(
            &mut handle,
            |e| !matches!(e, DeviceEvent::Telemetry(t) if t.power == Some(Watts(200.0))),
        )
        .await;
        assert_eq!(
            next,
            DeviceEvent::Telemetry(Telemetry {
                power: Some(Watts(77.0)),
                ..Telemetry::default()
            })
        );
    }

    #[tokio::test]
    async fn a_trainer_gone_silent_is_connected_again() {
        let (trainer, address, _written) = FakeTrainer::new(&[ftms::SERVICE]).await;
        let mut handle = spawn(
            address.to_string(),
            None,
            address,
            true,
            Duration::from_millis(200),
        );
        // Kept open: only the silence tells that the trainer is gone.
        let _silent = trainer.serve(2).await;
        event_where(&mut handle, |e| *e == DeviceEvent::Disconnected).await;
        assert_eq!(
            event(&mut handle).await,
            DeviceEvent::Failed(DeviceError::from(ProtocolError::Silent).to_string())
        );
        let _stream = trainer.serve(2).await;
        event_where(&mut handle, |e| *e == DeviceEvent::Connected).await;
    }

    #[tokio::test]
    async fn a_device_that_is_no_ftms_trainer_says_so() {
        let (trainer, address, _written) = FakeTrainer::new(&[heart_rate::SERVICE]).await;
        let mut handle = connect(address, true);
        let (mut stream, _) = trainer.listener.accept().await.unwrap();
        trainer.answer(&mut stream, &mut Vec::new()).await;
        assert_eq!(event(&mut handle).await, DeviceEvent::Disconnected);
        let DeviceEvent::Failed(reason) = event(&mut handle).await else {
            panic!("no reason told")
        };
        assert!(reason.contains("FTMS"), "{reason}");
    }
}
