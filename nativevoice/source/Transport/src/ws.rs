// Minimal adaptation of fixed voicekey ws.rs; Apache-2.0.
use anyhow::{bail, Result};
use futures_util::{SinkExt, StreamExt};
use tokio::net::TcpStream;
use tokio_tungstenite::{MaybeTlsStream, WebSocketStream};
use tokio_tungstenite::tungstenite::{client::IntoClientRequest, http::HeaderValue,
    protocol::WebSocketConfig, Message};

pub const REQUEST_TIMEOUT: std::time::Duration=std::time::Duration::from_secs(15);
pub const MAX_REPLY: usize=1024*1024;
pub type Ws=WebSocketStream<MaybeTlsStream<TcpStream>>;

pub async fn connect() -> Result<Ws> {
    // No alternate endpoints, custom CA, key logging, proxy, or insecure TLS.
    let mut req="wss://wetype.weixin.qq.com/".into_client_request()?;
    req.headers_mut().insert("sec-websocket-protocol",HeaderValue::from_static("wxws_pb"));
    let mut cfg=WebSocketConfig::default();
    cfg.max_message_size=Some(MAX_REPLY);
    cfg.max_frame_size=Some(MAX_REPLY);
    cfg.max_write_buffer_size=MAX_REPLY;
    let fut=tokio_tungstenite::connect_async_with_config(req,Some(cfg),false);
    let (ws,response)=tokio::time::timeout(REQUEST_TIMEOUT,fut).await??;
    if response.headers().get("Sec-WebSocket-Protocol").and_then(|v|v.to_str().ok())!=Some("wxws_pb") {
        bail!("websocket subprotocol");
    }
    Ok(ws)
}
// Called ONLY inside the 15s roundtrip deadline (send, control flush, receive).
pub async fn recv(ws: &mut Ws) -> Result<Vec<u8>> {
    loop {
        match ws.next().await {
            Some(Ok(Message::Binary(b))) => {
                if b.len()>MAX_REPLY { bail!("reply cap"); }
                return Ok(b.to_vec());
            }
            Some(Ok(Message::Ping(_))) => ws.flush().await?,
            Some(Ok(Message::Pong(_))) => {},
            _ => bail!("websocket closed or non-binary reply"),
        }
    }
}
