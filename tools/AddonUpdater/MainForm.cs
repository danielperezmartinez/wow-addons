using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Text;
using System.Threading.Tasks;
using System.Windows.Forms;
using AddonUpdater.Core;

namespace AddonUpdater
{
    /// <summary>
    /// Main window. It only touches files: Interface\AddOns (with the game closed)
    /// and the SavedVariables the game has already written. See docs/normas.md.
    /// </summary>
    internal sealed class MainForm : Form
    {
        private const string ActionInstall = "Instalar";
        private const string ActionUpdate = "Actualizar";
        private const string ActionNone = "—";

        // Process names of the game clients (Forever runs the retail executable, Wow.exe).
        private static readonly string[] GameProcesses = { "Wow", "WowT", "WowB", "WowClassic", "WowClassicT", "WowClassicB" };

        private readonly string _version = Application.ProductVersion;
        private readonly Settings _settings = Settings.Load();
        private readonly ReleaseClient _client;

        private readonly TextBox _pathBox = new TextBox { ReadOnly = true, Dock = DockStyle.Fill };
        private readonly Button _browseButton = new Button { Text = "Examinar…", AutoSize = true };
        private readonly DataGridView _grid = new DataGridView();
        private readonly Button _checkButton = new Button { Text = "Comprobar", AutoSize = true };
        private readonly Button _updateAllButton = new Button { Text = "Actualizar todo", AutoSize = true };
        private readonly Button _exportButton = new Button { Text = "Exportar errores", AutoSize = true };
        private readonly CheckBox _taintCheck = new CheckBox { Text = "Incluir taint.log", AutoSize = true, Margin = new Padding(12, 7, 3, 3) };
        private readonly LinkLabel _showExportLink = new LinkLabel { Text = "Mostrar el fichero", AutoSize = true, Visible = false, Margin = new Padding(12, 8, 3, 3) };
        private readonly Label _status = new Label { AutoSize = true, Dock = DockStyle.Fill, Padding = new Padding(0, 6, 0, 0) };

        private Dictionary<string, string> _available;
        private string _lastExport;
        private bool _busy;

        public MainForm()
        {
            _client = new ReleaseClient(_version);
            Text = $"wow-addons · instalador {_version}";
            AutoScaleMode = AutoScaleMode.Dpi;
            Font = SystemFonts.MessageBoxFont;
            ClientSize = new Size(760, 440);
            MinimumSize = new Size(560, 320);
            StartPosition = FormStartPosition.CenterScreen;

            BuildLayout();

            _browseButton.Click += (s, e) => Browse();
            _checkButton.Click += async (s, e) => await CheckAsync();
            _updateAllButton.Click += async (s, e) => await InstallAsync(OutdatedInstalled());
            _exportButton.Click += async (s, e) => await ExportAsync();
            _showExportLink.LinkClicked += (s, e) => ShowExport();
            _grid.CellContentClick += async (s, e) => await OnGridClick(e);
            Load += async (s, e) => await OnLoadAsync();
            FormClosed += (s, e) => _client.Dispose();
        }

        private string GameDir => _settings.GamePath;

        private void BuildLayout()
        {
            var root = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 1, RowCount = 4, Padding = new Padding(10) };
            root.RowStyles.Add(new RowStyle(SizeType.AutoSize));
            root.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
            root.RowStyles.Add(new RowStyle(SizeType.AutoSize));
            root.RowStyles.Add(new RowStyle(SizeType.AutoSize));

            var pathRow = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 3, AutoSize = true };
            pathRow.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
            pathRow.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
            pathRow.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
            pathRow.Controls.Add(new Label { Text = "Carpeta del juego:", AutoSize = true, Anchor = AnchorStyles.Left }, 0, 0);
            pathRow.Controls.Add(_pathBox, 1, 0);
            pathRow.Controls.Add(_browseButton, 2, 0);

            _grid.Dock = DockStyle.Fill;
            _grid.ReadOnly = true;
            _grid.AllowUserToAddRows = false;
            _grid.AllowUserToDeleteRows = false;
            _grid.AllowUserToResizeRows = false;
            _grid.RowHeadersVisible = false;
            _grid.SelectionMode = DataGridViewSelectionMode.FullRowSelect;
            _grid.MultiSelect = false;
            _grid.AutoSizeColumnsMode = DataGridViewAutoSizeColumnsMode.Fill;
            _grid.BackgroundColor = SystemColors.Window;
            _grid.Columns.Add(new DataGridViewTextBoxColumn { Name = "Addon", HeaderText = "Addon", FillWeight = 34 });
            _grid.Columns.Add(new DataGridViewTextBoxColumn { Name = "Installed", HeaderText = "Instalada", FillWeight = 16 });
            _grid.Columns.Add(new DataGridViewTextBoxColumn { Name = "Available", HeaderText = "Disponible", FillWeight = 16 });
            _grid.Columns.Add(new DataGridViewTextBoxColumn { Name = "State", HeaderText = "Estado", FillWeight = 20 });
            _grid.Columns.Add(new DataGridViewButtonColumn { Name = "Action", HeaderText = "", FillWeight = 14, FlatStyle = FlatStyle.System });

            var buttons = new FlowLayoutPanel { Dock = DockStyle.Fill, AutoSize = true, WrapContents = true, Margin = new Padding(0, 6, 0, 0) };
            buttons.Controls.AddRange(new Control[] { _checkButton, _updateAllButton, _exportButton, _taintCheck, _showExportLink });

            root.Controls.Add(pathRow, 0, 0);
            root.Controls.Add(_grid, 0, 1);
            root.Controls.Add(buttons, 0, 2);
            root.Controls.Add(_status, 0, 3);
            Controls.Add(root);
        }

        private async Task OnLoadAsync()
        {
            if (string.IsNullOrEmpty(GameDir) || !GamePaths.LooksLikeClient(GameDir))
            {
                string found = GamePaths.FindDefault();
                if (found != null)
                {
                    _settings.GamePath = found;
                    TrySaveSettings();
                }
                else
                {
                    _settings.GamePath = null;
                }
            }
            _pathBox.Text = GameDir ?? string.Empty;
            await CheckAsync();
        }

        private void Browse()
        {
            using (var dialog = new FolderBrowserDialog
            {
                Description = "Elige la carpeta del juego: World of Warcraft\\_forever_ (o World of Warcraft).",
                ShowNewFolderButton = false,
                SelectedPath = GameDir ?? string.Empty,
            })
            {
                if (dialog.ShowDialog(this) != DialogResult.OK) return;
                string normalized = GamePaths.Normalize(dialog.SelectedPath);
                if (normalized == null)
                {
                    MessageBox.Show(this,
                        "Esa carpeta no parece del juego: no tiene Interface, WTF ni Wow.exe.\n\nElige World of Warcraft\\_forever_.",
                        Text, MessageBoxButtons.OK, MessageBoxIcon.Warning);
                    return;
                }
                _settings.GamePath = normalized;
                TrySaveSettings();
                _pathBox.Text = normalized;
                FillGrid();
                SetStatus("Carpeta guardada.");
            }
        }

        private void TrySaveSettings()
        {
            try
            {
                _settings.Save();
            }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException)
            {
                SetStatus("No se pudo guardar la configuración: " + e.Message);
            }
        }

        private async Task CheckAsync()
        {
            if (_busy) return;
            SetBusy(true);
            SetStatus("Comprobando la release latest…");
            try
            {
                _available = await _client.GetVersionsAsync();
                FillGrid();
                int pending = OutdatedInstalled().Count;
                SetStatus(GameDir == null
                    ? "Elige la carpeta del juego con Examinar."
                    : pending == 0 ? "Todo al día." : $"{pending} addon(s) con versión nueva.");
            }
            catch (Exception e) when (IsExpected(e))
            {
                FillGrid();
                SetStatus("No se pudo comprobar: " + Message(e));
            }
            finally
            {
                SetBusy(false);
            }
        }

        private void FillGrid()
        {
            _grid.Rows.Clear();
            if (_available == null) return;
            foreach (string name in _available.Keys.Where(AddonInstaller.IsValidAddonName).OrderBy(n => n, StringComparer.OrdinalIgnoreCase))
            {
                string installed = InstalledVersion(name);
                string available = _available[name];
                string state;
                string action;
                if (GameDir == null)
                {
                    state = "Sin carpeta";
                    action = ActionNone;
                }
                else if (installed == null)
                {
                    bool folder = Directory.Exists(Path.Combine(GamePaths.AddOnsDir(GameDir), name));
                    state = folder ? "Sin versión" : "No instalado";
                    action = folder ? ActionUpdate : ActionInstall;
                }
                else if (installed == available)
                {
                    state = "Al día";
                    action = ActionNone;
                }
                else
                {
                    state = "Versión nueva";
                    action = ActionUpdate;
                }
                _grid.Rows.Add(name, installed ?? "—", available, state, action);
            }
        }

        private string InstalledVersion(string name)
        {
            if (GameDir == null) return null;
            try
            {
                return Toc.ReadInstalledVersion(Path.Combine(GamePaths.AddOnsDir(GameDir), name), name);
            }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException)
            {
                return null;
            }
        }

        /// <summary>Installed addons whose version differs from the release.</summary>
        private List<string> OutdatedInstalled()
        {
            var list = new List<string>();
            foreach (DataGridViewRow row in _grid.Rows)
            {
                if ((string)row.Cells["Action"].Value == ActionUpdate) list.Add((string)row.Cells["Addon"].Value);
            }
            return list;
        }

        private async Task OnGridClick(DataGridViewCellEventArgs e)
        {
            if (e.RowIndex < 0 || _grid.Columns[e.ColumnIndex].Name != "Action") return;
            DataGridViewRow row = _grid.Rows[e.RowIndex];
            string action = (string)row.Cells["Action"].Value;
            if (action == ActionInstall || action == ActionUpdate)
            {
                await InstallAsync(new List<string> { (string)row.Cells["Addon"].Value });
            }
        }

        private async Task InstallAsync(List<string> names)
        {
            if (_busy) return;
            if (GameDir == null)
            {
                SetStatus("Elige la carpeta del juego con Examinar.");
                return;
            }
            if (names.Count == 0)
            {
                SetStatus("No hay nada que actualizar.");
                return;
            }

            SetBusy(true);
            var done = new List<string>();
            var failed = new List<string>();
            try
            {
                foreach (string name in names)
                {
                    // Checked before each addon: the game must not be running while files change.
                    if (IsGameRunning())
                    {
                        MessageBox.Show(this,
                            "El juego está abierto. Ciérralo y vuelve a pulsar el botón: con el juego abierto no se toca Interface\\AddOns.",
                            Text, MessageBoxButtons.OK, MessageBoxIcon.Warning);
                        break;
                    }

                    SetStatus($"Descargando {name}…");
                    string zip = Path.Combine(GamePaths.StagingDir(GameDir), name + ".zip");
                    try
                    {
                        await _client.DownloadAddonAsync(name, zip);
                        SetStatus($"Instalando {name}…");
                        string game = GameDir;
                        await Task.Run(() => AddonInstaller.Install(zip, game, name));
                        done.Add(name);
                    }
                    catch (Exception e) when (IsExpected(e))
                    {
                        failed.Add($"{name}: {Message(e)}");
                    }
                    finally
                    {
                        TryDelete(zip);
                    }
                }
            }
            finally
            {
                AddonInstaller.CleanStaging(GameDir);
                FillGrid();
                SetBusy(false);
            }

            var summary = new StringBuilder();
            if (done.Count > 0) summary.Append("Instalado: ").Append(string.Join(", ", done)).Append(". ");
            if (failed.Count > 0)
            {
                summary.Append("Fallo en ").Append(string.Join("; ", failed));
                MessageBox.Show(this, string.Join("\n", failed), Text, MessageBoxButtons.OK, MessageBoxIcon.Error);
            }
            SetStatus(summary.Length > 0 ? summary.ToString().Trim() : "Cancelado.");
        }

        private async Task ExportAsync()
        {
            if (_busy) return;
            if (GameDir == null)
            {
                SetStatus("Elige la carpeta del juego con Examinar.");
                return;
            }

            SetBusy(true);
            SetStatus("Leyendo los registros de errores…");
            try
            {
                string game = GameDir;
                bool taint = _taintCheck.Checked;
                DateTime now = DateTime.Now;
                ErrorExportResult result = await Task.Run(() => ErrorExport.Build(game, taint, now, TimeZoneInfo.Local, _version));

                string desktop = Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory);
                string file = Path.Combine(desktop, ErrorExport.FileName(now));
                File.WriteAllText(file, result.Text, new UTF8Encoding(true));
                _lastExport = file;
                _showExportLink.Visible = true;

                string warn = result.Warnings.Count > 0 ? $" Avisos: {result.Warnings.Count} (dentro del fichero)." : "";
                SetStatus($"Exportado en el Escritorio: {Path.GetFileName(file)} · {result.Logs} registro(s), {result.Errors} error(es).{warn}");
            }
            catch (Exception e) when (IsExpected(e))
            {
                SetStatus("No se pudo exportar: " + Message(e));
            }
            finally
            {
                SetBusy(false);
            }
        }

        private void ShowExport()
        {
            if (_lastExport == null || !File.Exists(_lastExport)) return;
            Process.Start("explorer.exe", "/select,\"" + _lastExport + "\"");
        }

        private static bool IsGameRunning()
        {
            foreach (string name in GameProcesses)
            {
                Process[] found = Process.GetProcessesByName(name);
                bool running = found.Length > 0;
                foreach (Process p in found) p.Dispose();
                if (running) return true;
            }
            return false;
        }

        private static bool IsExpected(Exception e) =>
            e is IOException || e is UnauthorizedAccessException || e is InvalidDataException
            || e is System.Net.Http.HttpRequestException || e is TaskCanceledException || e is FormatException;

        private static string Message(Exception e) =>
            e is TaskCanceledException ? "tiempo de espera agotado" : e.InnerException?.Message ?? e.Message;

        private static void TryDelete(string file)
        {
            try
            {
                if (File.Exists(file)) File.Delete(file);
            }
            catch (IOException)
            {
            }
            catch (UnauthorizedAccessException)
            {
            }
        }

        private void SetBusy(bool busy)
        {
            _busy = busy;
            UseWaitCursor = busy;
            foreach (Control c in new Control[] { _browseButton, _checkButton, _updateAllButton, _exportButton, _grid })
            {
                c.Enabled = !busy;
            }
        }

        private void SetStatus(string text) => _status.Text = text;
    }
}
