using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Markup;
using System.Windows.Media.Imaging;
using Microsoft.Win32;
using Forms = System.Windows.Forms;

class Setup {
    static Stream Resource(string name) {
        return Assembly.GetExecutingAssembly().GetManifestResourceStream(name);
    }

    static void Install(string folder, bool shortcut) {
        string temp = Path.Combine(Path.GetTempPath(), Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(temp);
        string file = Path.Combine(temp, "setup.exe");
        try {
            using (var input = Resource("payload"))
            using (var output = File.Create(file)) input.CopyTo(output);
            var info = new ProcessStartInfo(file) {
                UseShellExecute = false, WorkingDirectory = temp,
                Arguments = "/VERYSILENT /NORESTART /SUPPRESSMSGBOXES /DIR=\"" + folder +
                    "\" /TASKS=\"" + (shortcut ? "desktopicon" : "") + "\""
            };
            using (var process = Process.Start(info)) {
                process.WaitForExit();
                if (process.ExitCode != 0)
                    throw new IOException("Close HYFLIX and check the destination folder. Setup code " + process.ExitCode);
            }
        } finally {
            try { File.Delete(file); Directory.Delete(temp); }
            catch (IOException) {}
        }
    }

    [STAThread]
    public static void Main() {
        var window = (Window)XamlReader.Load(Resource("layout"));
        foreach (string name in new [] {"Logo", "Backdrop"})
            ((Image)window.FindName(name)).Source = BitmapFrame.Create(Resource(name));
        var action = (Button)window.FindName("Action");
        var shortcut = (CheckBox)window.FindName("Shortcut");
        var location = (TextBlock)window.FindName("Location");
        var choose = (Hyperlink)window.FindName("Choose");
        var heading = (TextBlock)window.FindName("Heading");
        var progress = (ProgressBar)window.FindName("Progress");
        string folder = (string)Registry.GetValue(
            @"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Uninstall\HYFLIX_is1",
            "InstallLocation", null) ?? Path.Combine(Environment.GetFolderPath(
                Environment.SpecialFolder.LocalApplicationData), "Programs", "HYFLIX");
        folder = folder.TrimEnd('\\');
        location.ToolTip = folder;
        choose.Click += delegate {
            using (var picker = new Forms.FolderBrowserDialog()) {
                picker.Description = "Choose a parent folder for HYFLIX";
                picker.SelectedPath = Path.GetDirectoryName(folder);
                if (picker.ShowDialog() != Forms.DialogResult.OK) return;
                folder = picker.SelectedPath;
                if (!String.Equals(Path.GetFileName(folder), "HYFLIX", StringComparison.OrdinalIgnoreCase))
                    folder = Path.Combine(folder, "HYFLIX");
                location.ToolTip = folder;
                choose.Inlines.Clear();
                choose.Inlines.Add(folder);
            }
        };
        bool busy = false, installed = false;
        window.Closing += (s,e) => e.Cancel = busy;
        action.Click += async delegate {
            if (busy) return;
            try {
                if (installed) {
                    Process.Start(new ProcessStartInfo(Path.Combine(folder, "hyflix.exe")) {
                        WorkingDirectory = folder, UseShellExecute = false
                    });
                    window.Close();
                    return;
                }
                busy = true;
                bool desktop = shortcut.IsChecked == true;
                heading.Text = "Installing HYFLIX…";
                action.Visibility = shortcut.Visibility = location.Visibility = Visibility.Collapsed;
                progress.Visibility = Visibility.Visible;
                await Task.Run(() => Install(folder, desktop));
                installed = true;
                heading.Text = "HYFLIX is ready";
                action.Content = "Launch HYFLIX";
            } catch (Exception error) {
                if (!installed) {
                    heading.Text = "Install HYFLIX";
                    shortcut.Visibility = location.Visibility = Visibility.Visible;
                }
                MessageBox.Show(window, error.Message, window.Title);
            } finally {
                progress.Visibility = Visibility.Collapsed;
                action.Visibility = Visibility.Visible;
                busy = false;
            }
        };
        new Application().Run(window);
    }
}
