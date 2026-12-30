const { app, BrowserWindow, shell, session, dialog } = require('electron');
const path = require('node:path');
const { fileURLToPath, pathToFileURL } = require('node:url');
const { autoUpdater } = require('electron-updater');

const appHtmlPath = path.resolve(__dirname, '..', 'dist', 'index.html');
const appHtmlUrl = pathToFileURL(appHtmlPath).href;

function isTrustedAppUrl(candidate) {
  try {
    const target = new URL(candidate);
    return target.protocol === 'file:' && path.resolve(fileURLToPath(target)) === appHtmlPath;
  } catch {
    return false;
  }
}

let mainWindow;

function notifyUpdate(title, message) {
  if (!mainWindow || mainWindow.isDestroyed()) return;
  dialog.showMessageBox(mainWindow, { type: 'info', title, message, buttons: ['OK'] });
}

function createWindow() {
  const win = new BrowserWindow({
    width: 1440,
    height: 920,
    minWidth: 1050,
    minHeight: 700,
    show: false,
    autoHideMenuBar: true,
    backgroundColor: '#071b2b',
    webPreferences: {
      contextIsolation: true,
      nodeIntegration: false,
      sandbox: true
    }
  });
  mainWindow = win;

  win.webContents.on('will-navigate', (event, navigationUrl) => {
    if (!isTrustedAppUrl(navigationUrl)) event.preventDefault();
  });

  win.once('ready-to-show', () => win.show());

  win.webContents.setWindowOpenHandler(({ url }) => {
    if (url.startsWith('https://') || url.startsWith('http://')) shell.openExternal(url);
    return { action: 'deny' };
  });

  win.loadURL(appHtmlUrl);
}

function configureAutoUpdates() {
  if (!app.isPackaged) return;

  autoUpdater.autoDownload = true;
  autoUpdater.autoInstallOnAppQuit = true;
  autoUpdater.allowDowngrade = false;

  autoUpdater.on('checking-for-update', () => {
    console.log('[AquaGest] A verificar actualizações…');
  });

  autoUpdater.on('update-available', info => {
    notifyUpdate('Actualização do AquaGest', `Foi encontrada a versão ${info.version}. A aplicação vai descarregar a actualização em segundo plano.`);
  });

  autoUpdater.on('update-not-available', () => {
    console.log('[AquaGest] A aplicação já está actualizada.');
  });

  autoUpdater.on('download-progress', progress => {
    if (mainWindow && !mainWindow.isDestroyed()) {
      mainWindow.setTitle(`AquaGest — A actualizar ${Math.round(progress.percent)}%`);
    }
  });

  autoUpdater.on('update-downloaded', async info => {
    if (!mainWindow || mainWindow.isDestroyed()) return;
    mainWindow.setTitle('AquaGest');
    const result = await dialog.showMessageBox(mainWindow, {
      type: 'info',
      title: 'Actualização pronta',
      message: `A versão ${info.version} foi descarregada. Reinicia agora para concluir a actualização.`,
      buttons: ['Reiniciar agora', 'Mais tarde'],
      defaultId: 0,
      cancelId: 1
    });
    if (result.response === 0) autoUpdater.quitAndInstall(false, true);
  });

  autoUpdater.on('error', error => {
    console.error('[AquaGest] Falha na actualização automática:', error);
  });

  // Atraso curto para a janela abrir antes de verificar a versão publicada.
  setTimeout(() => autoUpdater.checkForUpdates().catch(error => {
    console.error('[AquaGest] Não foi possível verificar actualizações:', error);
  }), 8000);
}

app.whenReady().then(() => {
  session.defaultSession.setPermissionRequestHandler((webContents, permission, callback, details) => {
    const requestingUrl = details?.requestingUrl || webContents?.getURL() || '';
    callback(Boolean(webContents && isTrustedAppUrl(requestingUrl) && permission === 'geolocation'));
  });

  session.defaultSession.setPermissionCheckHandler((webContents, permission) => {
    return Boolean(webContents && isTrustedAppUrl(webContents.getURL()) && permission === 'geolocation');
  });

  createWindow();
  configureAutoUpdates();

  app.on('activate', () => {
    if (BrowserWindow.getAllWindows().length === 0) createWindow();
  });
});

app.on('window-all-closed', () => {
  if (process.platform !== 'darwin') app.quit();
});
