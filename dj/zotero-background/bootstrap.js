const CONTROL_PORT = 23120;

var ZoteroBackground = {
  mainWindow: null,
  serverSocket: null,
  lockedWindows: new Map(),
  requestedVisible: false,
  quitting: false,

  log(message) {
    Zotero.debug(`DJZoteroBackground: ${message}`);
  },

  start(reason) {
    this.requestedVisible = reason !== APP_STARTUP;

    try {
      Services.obs.addObserver(this.quitObserver, "quit-application-requested");
      this.startServer();
    } catch (error) {
      this.log(`failed to start control service: ${error}`);
    }

    for (const window of Zotero.getMainWindows()) {
      this.attachWindow(window);
    }
  },

  startServer() {
    this.serverSocket = Components.classes[
      "@mozilla.org/network/server-socket;1"
    ].createInstance(Components.interfaces.nsIServerSocket);
    this.serverSocket.init(CONTROL_PORT, true, -1);
    this.serverSocket.asyncListen({
      onSocketAccepted: (_socket, transport) => {
        try {
          this.readCommand(transport.openInputStream(0, 0, 0));
        } catch (error) {
          this.log(`failed to read control command: ${error}`);
        }
      },
      onStopListening: (_socket, status) => {
        this.log(`control service stopped with status ${status}`);
      },
    });
    this.log(`listening on 127.0.0.1:${CONTROL_PORT}`);
  },

  readCommand(inputStream) {
    const classes = Components.classes;
    const interfaces = Components.interfaces;
    const pump = classes[
      "@mozilla.org/network/input-stream-pump;1"
    ].createInstance(interfaces.nsIInputStreamPump);
    pump.init(inputStream, -1, -1, true);
    pump.asyncRead({
      onStartRequest: () => {},
      onStopRequest: () => {},
      onDataAvailable: (_request, stream, _offset, count) => {
        const reader = classes[
          "@mozilla.org/scriptableinputstream;1"
        ].createInstance(interfaces.nsIScriptableInputStream);
        reader.init(stream);
        this.handleCommand(reader.read(count).trim());
      },
    });
  },

  handleCommand(command) {
    if (command === "SHOW") {
      this.requestedVisible = true;
      this.show();
      return;
    }
    if (command === "HIDE") {
      this.requestedVisible = false;
      this.hide();
      return;
    }
    this.log(`ignored unknown command: ${command}`);
  },

  attachWindow(window) {
    if (!window || this.lockedWindows.has(window)) {
      return;
    }

    try {
      this.mainWindow = window;
      const closeHandler = (event) => {
        if (this.quitting) {
          return;
        }
        event.preventDefault();
        event.stopImmediatePropagation();
        this.requestedVisible = false;
        this.hide();
      };
      window.addEventListener("close", closeHandler, true);
      this.lockedWindows.set(window, closeHandler);

      if (this.requestedVisible) {
        this.show();
      } else {
        this.hide();
      }
    } catch (error) {
      this.log(`failed to attach Zotero window: ${error}`);
    }
  },

  detachWindow(window) {
    const closeHandler = this.lockedWindows.get(window);
    if (closeHandler) {
      window.removeEventListener("close", closeHandler, true);
      this.lockedWindows.delete(window);
    }
    if (this.mainWindow === window) {
      this.mainWindow = null;
    }
  },

  getBaseWindow(window) {
    const interfaces = Components.interfaces;
    const requestor = window.docShell.treeOwner.QueryInterface(
      interfaces.nsIInterfaceRequestor,
    );
    return requestor.getInterface(interfaces.nsIBaseWindow);
  },

  hide() {
    if (!this.mainWindow) {
      return;
    }
    try {
      this.getBaseWindow(this.mainWindow).visibility = false;
      this.log("window hidden");
    } catch (error) {
      this.log(`failed to hide Zotero window: ${error}`);
    }
  },

  show() {
    if (!this.mainWindow) {
      return;
    }
    try {
      this.getBaseWindow(this.mainWindow).visibility = true;
      this.mainWindow.restore();
      this.mainWindow.focus();
      this.log("window shown");
    } catch (error) {
      this.log(`failed to show Zotero window: ${error}`);
    }
  },

  quitObserver: {
    observe() {
      ZoteroBackground.quitting = true;
    },
  },

  stop() {
    this.quitting = true;
    try {
      Services.obs.removeObserver(
        this.quitObserver,
        "quit-application-requested",
      );
    } catch (error) {
      this.log(`failed to remove quit observer: ${error}`);
    }
    if (this.serverSocket) {
      this.serverSocket.close();
      this.serverSocket = null;
    }
    for (const window of [...this.lockedWindows.keys()]) {
      this.detachWindow(window);
    }
  },
};

function install() {}

function uninstall() {}

async function startup(_data, reason) {
  await Zotero.initializationPromise;
  ZoteroBackground.start(reason);
}

function shutdown(_data, reason) {
  if (reason !== APP_SHUTDOWN) {
    ZoteroBackground.stop();
  }
}

function onMainWindowLoad({ window }) {
  ZoteroBackground.attachWindow(window);
}

function onMainWindowUnload({ window }) {
  ZoteroBackground.detachWindow(window);
}
