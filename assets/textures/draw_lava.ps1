# Dibuja las texturas de la lava de Torres del Caos (se repiten sin costuras):
#   lava_veins.png  opaca: costra oscura con venas brillantes de magma
#   lava_glow.png   con transparencia: manchas de brillo que se mueven por encima
# Uso: powershell -File draw_lava.ps1 -OutDir <carpeta>
param([string]$OutDir = $PSScriptRoot)

Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @"
using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;

public static class LavaTex {
    // Ruido periódico: suma de ondas con frecuencias enteras, así el borde izquierdo encaja con el derecho.
    static double Noise(double x, double y, int n, int seed, int octaves) {
        var rnd = new Random(seed);
        double v = 0, amp = 1, total = 0;
        for (int o = 0; o < octaves; o++) {
            int waves = 4;
            for (int w = 0; w < waves; w++) {
                int kx = rnd.Next(-(o + 2), o + 3);
                int ky = rnd.Next(-(o + 2), o + 3);
                if (kx == 0 && ky == 0) kx = 1;
                double phase = rnd.NextDouble() * Math.PI * 2;
                v += amp * Math.Sin(2 * Math.PI * (kx * x + ky * y) / n + phase);
                total += amp;
            }
            amp *= 0.55;
        }
        return v / total;
    }

    static double Clamp(double v) { return v < 0 ? 0 : (v > 1 ? 1 : v); }

    static byte B(double v) { return (byte)(Clamp(v) * 255); }

    public static void Veins(string path, int n) {
        var bmp = new Bitmap(n, n, PixelFormat.Format32bppArgb);
        var data = bmp.LockBits(new Rectangle(0, 0, n, n), ImageLockMode.WriteOnly, PixelFormat.Format32bppArgb);
        var buf = new byte[n * n * 4];
        for (int y = 0; y < n; y++) {
            for (int x = 0; x < n; x++) {
                // Deformar las coordenadas con otro ruido: venas curvas, no rectas.
                double wx = x + 18 * Noise(x, y, n, 7, 3);
                double wy = y + 18 * Noise(x, y, n, 11, 3);
                double ridge = 1 - Math.Abs(Noise(wx, wy, n, 3, 4)); // 1 en las venas
                double vein = Math.Pow(Clamp((ridge - 0.72) / 0.28), 1.6);
                double crust = 0.5 + 0.5 * Noise(x, y, n, 21, 4);
                // Costra: marrón rojizo oscuro; vena: naranja que pasa a amarillo en el centro.
                double r = 0.16 + 0.10 * crust + vein * 0.84;
                double g = 0.04 + 0.04 * crust + vein * (0.25 + 0.55 * vein);
                double b = 0.03 + 0.03 * crust + vein * 0.12 * vein;
                int i = (y * n + x) * 4;
                buf[i] = B(b); buf[i + 1] = B(g); buf[i + 2] = B(r); buf[i + 3] = 255;
            }
        }
        Marshal.Copy(buf, 0, data.Scan0, buf.Length);
        bmp.UnlockBits(data);
        bmp.Save(path, ImageFormat.Png);
        bmp.Dispose();
    }

    public static void Glow(string path, int n) {
        var bmp = new Bitmap(n, n, PixelFormat.Format32bppArgb);
        var data = bmp.LockBits(new Rectangle(0, 0, n, n), ImageLockMode.WriteOnly, PixelFormat.Format32bppArgb);
        var buf = new byte[n * n * 4];
        for (int y = 0; y < n; y++) {
            for (int x = 0; x < n; x++) {
                double v = 0.5 + 0.5 * Noise(x, y, n, 42, 3);
                double a = Math.Pow(Clamp((v - 0.42) / 0.5), 1.1);
                int i = (y * n + x) * 4;
                buf[i] = B(0.15 + 0.2 * a); buf[i + 1] = B(0.55 + 0.4 * a); buf[i + 2] = 255; buf[i + 3] = B(a * 0.85);
            }
        }
        Marshal.Copy(buf, 0, data.Scan0, buf.Length);
        bmp.UnlockBits(data);
        bmp.Save(path, ImageFormat.Png);
        bmp.Dispose();
    }
}
"@

New-Item -ItemType Directory -Force $OutDir | Out-Null
[LavaTex]::Veins((Join-Path $OutDir "lava_veins.png"), 512)
[LavaTex]::Glow((Join-Path $OutDir "lava_glow.png"), 512)
"ok"
