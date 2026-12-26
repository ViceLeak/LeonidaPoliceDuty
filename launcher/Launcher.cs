using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Windows.Forms;

[assembly: AssemblyTitle("Leonida Police Duty")]
[assembly: AssemblyProduct("Leonida Police Duty")]
[assembly: AssemblyCompany("ViceLagon")]
[assembly: AssemblyVersion("1.1.0.0")]

public static class Program
{
    [STAThread]
    public static void Main()
    {
        try
        {
            string root = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), @"ViceLagon\LeonidaPoliceDuty");
            string launcher = Path.Combine(root, "Launcher.ps1");
            if (!File.Exists(launcher)) throw new Exception("Launcher introuvable : " + launcher);
            ProcessStartInfo info = new ProcessStartInfo();
            info.FileName = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe");
            info.Arguments = "-NoProfile -STA -ExecutionPolicy RemoteSigned -File \"" + launcher + "\"";
            info.WorkingDirectory = root;
            info.UseShellExecute = false;
            info.CreateNoWindow = true;
            Process.Start(info);
        }
        catch (Exception ex)
        {
            MessageBox.Show(ex.Message, "Leonida Police Duty", MessageBoxButtons.OK, MessageBoxIcon.Error);
        }
    }
}
