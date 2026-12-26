param([string]$Vise)
# Fabrique les phrases du central avec la voix francaise de Windows. A relancer si les textes changent.
$ErrorActionPreference = "Stop"
if (-not $Vise) { $Vise = Read-Host "Chemin du dossier VISE (celui qui contient vise.ini)" }
$v = $Vise.Trim().Trim([char]34)
$filtre = @'
using System; using System.IO;
public static class LpdRadio {
  static double[] Bande(double[] s, double f, double r, bool haut) {
    double w = 2 * Math.PI * f / r, c = Math.Cos(w), a = Math.Sin(w) / 1.414, n = 1 + a;
    double b0 = (haut ? 1 + c : 1 - c) / 2 / n, b1 = (haut ? -(1 + c) : 1 - c) / n, a1 = -2 * c / n, a2 = (1 - a) / n;
    double x1 = 0, x2 = 0, y1 = 0, y2 = 0; double[] o = new double[s.Length];
    for (int i = 0; i < s.Length; i++) { double y = b0 * s[i] + b1 * x1 + b0 * x2 - a1 * y1 - a2 * y2; x2 = x1; x1 = s[i]; y2 = y1; y1 = y; o[i] = y; }
    return o;
  }
  public static void Filtrer(string src, string dst, bool debut, bool fin) {
    byte[] d = File.ReadAllBytes(src); int p = 12, r = 16000, at = 44, n = d.Length - 44;
    while (p + 8 <= d.Length) {
      string id = System.Text.Encoding.ASCII.GetString(d, p, 4); int t = BitConverter.ToInt32(d, p + 4);
      if (id == "fmt ") r = BitConverter.ToInt32(d, p + 12);
      if (id == "data") { at = p + 8; n = Math.Min(t, d.Length - at); break; }
      p += 8 + t + (t & 1);
    }
    double[] s = new double[n / 2]; for (int i = 0; i < s.Length; i++) s[i] = BitConverter.ToInt16(d, at + 2 * i) / 32768.0;
    int g = 0, h = s.Length - 1; while (g < h && Math.Abs(s[g]) < 0.01) g++; while (h > g && Math.Abs(s[h]) < 0.01) h--;
    double[] v = new double[h - g + 1]; Array.Copy(s, g, v, 0, v.Length);
    v = Bande(Bande(Bande(Bande(v, 350, r, true), 350, r, true), 3000, r, false), 3000, r, false);
    double max = 0.01; foreach (double e in v) max = Math.Max(max, Math.Abs(e));
    int a = (int)(r * (debut ? 0.42 : 0.10)), z = (int)(r * (fin ? 0.22 : 0.10)); double[] o = new double[a + v.Length + z];
    Random q = new Random(7);
    for (int i = 0; i < o.Length; i++) {
      double e = (q.NextDouble() - 0.5) * 0.018, t = i / (double)r;
      if (debut && t < 0.09) e += 0.22 * Math.Sin(2 * Math.PI * 880 * t);
      if (debut && t >= 0.12 && t < 0.24) e += 0.22 * Math.Sin(2 * Math.PI * 1175 * t);
      if (i >= a && i < a + v.Length) e += 0.75 * Math.Tanh(2.6 * v[i - a] / max);
      if (fin && i > a + v.Length + r / 20) e += (q.NextDouble() - 0.5) * 0.30 * (o.Length - i) / z;
      o[i] = Math.Max(-1, Math.Min(1, e));
    }
    using (BinaryWriter b = new BinaryWriter(File.Create(dst))) {
      b.Write(System.Text.Encoding.ASCII.GetBytes("RIFF")); b.Write(36 + 2 * o.Length); b.Write(System.Text.Encoding.ASCII.GetBytes("WAVEfmt "));
      b.Write(16); b.Write((short)1); b.Write((short)1); b.Write(r); b.Write(2 * r); b.Write((short)2); b.Write((short)16);
      b.Write(System.Text.Encoding.ASCII.GetBytes("data")); b.Write(2 * o.Length); foreach (double e in o) b.Write((short)(e * 32000));
    }
  }
}
'@
function Parler($texte, $fichier) {
    $flux = New-Object -ComObject SAPI.SpFileStream
    $flux.Format.Type = 18
    $flux.Open($fichier, 3, $false)
    try { $script:lpdVoix.AudioOutputStream = $flux; $null = $script:lpdVoix.Speak($texte, 0) } finally { $flux.Close() }
}
function ChercherVoix($essai) {
    $script:lpdVoix = New-Object -ComObject SAPI.SpVoice
    $script:lpdVoix.Rate = 1
    foreach ($langue in "40C", "C0C", "100C", "80C") {
        foreach ($cle in "Speech_OneCore", "Speech") {
            try {
                $liste = New-Object -ComObject SAPI.SpObjectTokenCategory
                $liste.SetId("HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\$cle\Voices", $false)
                $choix = @($liste.EnumerateTokens("Language=$langue")) | Sort-Object { $_.GetDescription() -notmatch "Julie|Hortense|Caroline" }
            } catch { continue }
            foreach ($c in $choix) {
                try {
                    $script:lpdVoix.Voice = $c
                    Parler "Central, essai de la radio." $essai
                    if ((Get-Item -LiteralPath $essai).Length -gt 20000) { return $c.GetDescription() }
                } catch { }
            }
        }
    }
}
function Voix($source) {
    try {
        $dossier = "$v\scripts\lpd_voix"
        $null = New-Item -ItemType Directory -Path $dossier -Force
        $brut = Join-Path ([IO.Path]::GetTempPath()) "lpd-brut.wav"
        $nom = ChercherVoix $brut
        if (-not $nom) {
            Write-Host "Aucune voix francaise dans Windows : les appels resteront en sous-titres." -ForegroundColor Yellow
            Write-Host "Parametres > Heure et langue > Voix > Ajouter des voix > Francais, puis relance ce script."
            return
        }
        if (-not ("LpdRadio" -as [type])) { Add-Type -TypeDefinition $filtre }
        $clair = { param($s) [regex]::Replace($s, '\\u\{([0-9A-F]+)\}', { param($c) [string][char][Convert]::ToInt32($c.Groups[1].Value, 16) }) }
        $niveaux = [regex]::Match($source, 'radio\.level = \{"([^"]+)", "([^"]+)", "([^"]+)"\}')
        $phrases = New-Object Collections.ArrayList
        foreach ($a in [regex]::Matches($source, '(?m)^        (\w+) = \{(\d), "([^"]+)", \{"([^"]+)",\s+"([^"]+)"\},\s+"([^"]+)"\},')) {
            $g = $a.Groups
            $null = $phrases.Add(@("$($g[1].Value)_n", ("\u{C0} toutes les unit\u{E9}s. " + $g[3].Value + ". " + $niveaux.Groups[[int]$g[2].Value].Value + "."), $true, $false))
            $null = $phrases.Add(@("$($g[1].Value)_1", $g[4].Value, $false, $false))
            $null = $phrases.Add(@("$($g[1].Value)_2", $g[5].Value, $false, $false))
            $null = $phrases.Add(@("$($g[1].Value)_c", $g[6].Value, $false, $true))
        }
        $i = 0
        foreach ($cote in "au nord", "au nord-est", "\u{E0} l'est", "au sud-est", "au sud", "au sud-ouest", "\u{E0} l'ouest", "au nord-ouest") {
            $i++
            $null = $phrases.Add(@("lieu_$i", "Intervention $cote de votre position.", $false, $true))
        }
        $null = $phrases.Add(@("recu", "Bien re\u{E7}u, vous prenez l'appel.", $true, $false))
        $null = $phrases.Add(@("fin", "Appel trait\u{E9}. Bon travail, officier.", $true, $true))
        $null = $phrases.Add(@("service", "Prise de service enregistr\u{E9}e. Bonne patrouille, officier.", $true, $true))
        Write-Host "Creation de $($phrases.Count) phrases avec $nom : une a deux minutes..."
        foreach ($f in $phrases) {
            Parler (& $clair $f[1]) $brut
            [LpdRadio]::Filtrer($brut, (Join-Path $dossier "$($f[0]).wav"), $f[2], $f[3])
        }
        Remove-Item -LiteralPath $brut -Force -ErrorAction SilentlyContinue
        Write-Host "Voix du central pretes." -ForegroundColor Green
    } catch { Write-Host "Voix non creees : $($_.Exception.Message). Les sous-titres fonctionnent quand meme." -ForegroundColor Yellow }
}
Voix ([IO.File]::ReadAllText("$v\scripts\LeonidaPoliceDuty.luau"))
