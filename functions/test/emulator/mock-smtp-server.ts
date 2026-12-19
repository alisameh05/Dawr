import net from "node:net";

export interface CapturedSmtpMessage {
  readonly mailFrom: string;
  readonly rcptTo: string;
  readonly rawData: string;
  readonly receivedAt: Date;
}

export interface MockSmtpServer {
  readonly host: string;
  readonly port: number;
  readonly messages: CapturedSmtpMessage[];
  clear(): void;
  close(): Promise<void>;
}

/**
 * Starts a local loopback SMTP server for exercising real nodemailer EXT-03 calls
 * inside the isolated Firebase Emulators without network access.
 */
export async function startMockSmtpServer(
  port = 25025,
  host = "127.0.0.1",
): Promise<MockSmtpServer> {
  const messages: CapturedSmtpMessage[] = [];
  const sockets = new Set<net.Socket>();
  const timers = new Set<ReturnType<typeof setTimeout>>();

  const server = net.createServer((socket) => {
    sockets.add(socket);
    socket.on("close", () => {
      sockets.delete(socket);
    });

    let buffer = "";
    let inDataMode = false;
    let mailFrom = "";
    let rcptTo = "";

    socket.write("220 127.0.0.1 ESMTP DawrMock\r\n");

    const handleDataCompletion = (rawData: string) => {
      const normalizedRcpt = rcptTo.toLowerCase();
      messages.push({
        mailFrom,
        rcptTo,
        rawData,
        receivedAt: new Date(),
      });

      if (normalizedRcpt.startsWith("timeout-")) {
        // Hold open without responding so Email Dispatcher hits its 10s timeout.
        return;
      }

      if (normalizedRcpt.startsWith("fail-")) {
        socket.write("550 5.1.1 Simulated SMTP delivery failure\r\n");
        return;
      }

      if (normalizedRcpt.startsWith("slow-")) {
        const timer = setTimeout(() => {
          timers.delete(timer);
          if (!socket.destroyed) {
            socket.write("250 2.0.0 OK (slow)\r\n");
          }
        }, 1200);
        timers.add(timer);
        return;
      }

      socket.write("250 2.0.0 OK\r\n");
    };

    const handleCommandLine = (line: string) => {
      const upper = line.toUpperCase();
      if (upper.startsWith("EHLO")) {
        socket.write("250-127.0.0.1\r\n250 SIZE 10485760\r\n");
        return;
      }
      if (upper.startsWith("HELO")) {
        socket.write("250 127.0.0.1\r\n");
        return;
      }
      if (upper.startsWith("MAIL FROM:")) {
        const match = /<([^>]*)>/.exec(line);
        mailFrom = match?.[1] ?? line.slice(10).trim();
        socket.write("250 2.1.0 OK\r\n");
        return;
      }
      if (upper.startsWith("RCPT TO:")) {
        const match = /<([^>]*)>/.exec(line);
        rcptTo = match?.[1] ?? line.slice(8).trim();
        socket.write("250 2.1.5 OK\r\n");
        return;
      }
      if (upper === "DATA") {
        inDataMode = true;
        socket.write("354 End data with <CR><LF>.<CR><LF>\r\n");
        return;
      }
      if (upper === "RSET") {
        mailFrom = "";
        rcptTo = "";
        inDataMode = false;
        socket.write("250 2.0.0 OK\r\n");
        return;
      }
      if (upper === "NOOP") {
        socket.write("250 2.0.0 OK\r\n");
        return;
      }
      if (upper === "QUIT") {
        socket.write("221 2.0.0 Bye\r\n");
        socket.end();
        return;
      }
      socket.write("502 Command not implemented\r\n");
    };

    socket.on("data", (chunk: Buffer) => {
      buffer += chunk.toString("utf8");

      while (buffer.length > 0) {
        if (inDataMode) {
          const endIdx = buffer.indexOf("\r\n.\r\n");
          if (endIdx === -1) {
            break;
          }
          const body = buffer.slice(0, endIdx);
          buffer = buffer.slice(endIdx + 5);
          inDataMode = false;
          handleDataCompletion(body);
          continue;
        }

        const lineIdx = buffer.indexOf("\r\n");
        if (lineIdx === -1) {
          break;
        }
        const line = buffer.slice(0, lineIdx);
        buffer = buffer.slice(lineIdx + 2);
        handleCommandLine(line);
      }
    });
  });

  await new Promise<void>((resolve, reject) => {
    server.once("error", reject);
    server.listen(port, host, () => {
      server.removeListener("error", reject);
      resolve();
    });
  });

  return {
    host,
    port,
    messages,
    clear() {
      messages.length = 0;
    },
    async close() {
      for (const timer of timers) {
        clearTimeout(timer);
      }
      timers.clear();
      for (const socket of sockets) {
        socket.destroy();
      }
      sockets.clear();
      await new Promise<void>((resolve) => {
        server.close(() => resolve());
      });
    },
  };
}
