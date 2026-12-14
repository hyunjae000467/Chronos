using System;
using System.Diagnostics;
using System.IO;
using System.Net;
using System.Threading;

internal static class AdmissionArchiveLauncher
{
    private const string Url = "http://127.0.0.1:4173/";

    private static bool IsServerReady()
    {
        try
        {
            HttpWebRequest request = (HttpWebRequest)WebRequest.Create(Url + "api/archive");
            request.Timeout = 700;
            request.Proxy = null;
            using (HttpWebResponse response = (HttpWebResponse)request.GetResponse())
                return response.StatusCode == HttpStatusCode.OK;
        }
        catch { return false; }
    }

    private static void OpenBrowser()
    {
        Process.Start(new ProcessStartInfo { FileName = Url, UseShellExecute = true });
    }

    private static int Main()
    {
        string root = AppDomain.CurrentDomain.BaseDirectory;
        string serverScript = Path.Combine(root, "server.js");
        if (!File.Exists(serverScript) || !File.Exists(Path.Combine(root, "index.html")))
        {
            Console.WriteLine("Could not find index.html and server.js beside this launcher.");
            Console.WriteLine("Keep AdmissionArchive.exe in the project folder.");
            Console.ReadKey();
            return 1;
        }

        Directory.SetCurrentDirectory(root);
        Process server = null;
        if (!IsServerReady())
        {
            ProcessStartInfo start = new ProcessStartInfo();
            start.FileName = "node.exe";
            start.Arguments = "\"" + serverScript + "\"";
            start.WorkingDirectory = root;
            start.UseShellExecute = false;
            start.CreateNoWindow = false;
            try { server = Process.Start(start); }
            catch (Exception error)
            {
                Console.WriteLine("Node.js was not found. Install Node.js and try again.");
                Console.WriteLine(error.Message);
                Console.ReadKey();
                return 1;
            }

            bool ready = false;
            for (int i = 0; i < 40; i++)
            {
                if (server.HasExited) break;
                if (IsServerReady()) { ready = true; break; }
                Thread.Sleep(300);
            }
            if (!ready)
            {
                Console.WriteLine("The local server did not start. Check the Node.js output above.");
                if (!server.HasExited) server.WaitForExit();
                return 1;
            }
            Console.WriteLine("Local server started. Data is stored in data\\archive.json.");
        }
        else Console.WriteLine("The local server is already running.");

        try { OpenBrowser(); }
        catch (Exception error) { Console.WriteLine("Open this address in your browser: " + Url); Console.WriteLine(error.Message); }

        if (server != null)
        {
            Console.WriteLine("Keep this window open while using the archive. Press Ctrl+C to stop the server.");
            server.WaitForExit();
        }
        return 0;
    }
}
