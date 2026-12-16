// Tests du cœur C# (sans CAO) : sémantique, types, complexité asymptotique.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using CsHashTable;

static class Program
{
    static int fails = 0, total = 0;
    static void Check(bool ok, string name)
    {
        total++;
        if (!ok) { fails++; Console.WriteLine("FAIL " + name); }
        else Console.WriteLine("OK   " + name);
    }
    static bool Throws(Action a) { try { a(); return false; } catch (ArgumentException) { return true; } }

    static int Main()
    {
        var s = Datum.OfStr("foo");
        var t = new Table(false);
        Check(t.Get(s) == null, "get absent");
        Check(t.Put(s, Datum.OfInt(10)) == null, "put nouveau");
        Check(t.Get(Datum.OfStr("foo")).Int == 10, "get par égalité de contenu");
        Check(t.Put(s, Datum.OfInt(20)).Int == 10, "put remplace, rend l'ancien");
        Check(t.Count == 1, "count");
        Check(t.Remove(s).Int == 20 && t.Count == 0 && t.Remove(s) == null, "remove");

        // types distincts
        t.Put(Datum.OfInt(1), Datum.OfStr("int"));
        t.Put(Datum.OfReal(1.0), Datum.OfStr("real"));
        t.Put(Datum.OfStr("1"), Datum.OfStr("str"));
        t.Put(Datum.OfSym("a"), Datum.OfStr("sym"));
        Check(t.Count == 4, "int/real/str/sym distincts");
        Check(t.Get(Datum.OfSym("A")).Str == "sym", "symboles insensibles à la casse");
        Check(t.Get(Datum.OfStr("a")) == null, "chaîne != symbole");

        // nil comme valeur vs clé absente
        t.Put(Datum.OfStr("n"), Datum.Nil);
        Check(t.Get(Datum.OfStr("n")) == Datum.Nil, "valeur nil distincte de l'absence");

        // clés liste, ename
        var lk = Datum.OfList(new[] { Datum.OfInt(1), Datum.OfStr("x"), Datum.OfList(new[] { Datum.OfSym("y") }) });
        t.Put(lk, Datum.OfEname(255));
        var lk2 = Datum.OfList(new[] { Datum.OfInt(1), Datum.OfStr("x"), Datum.OfList(new[] { Datum.OfSym("y") }) });
        Check(t.Get(lk2).Kind == Kind.Ename && t.Get(lk2).Int == 255, "clé liste structurelle -> ename");
        t.Put(Datum.OfEname(255), Datum.OfStr("2A"));
        Check(t.Get(Datum.OfEname(255)).Str == "2A", "clé ename");
        Check(t.Get(Datum.OfInt(255)) == null, "ename != entier");
        Check(Throws(() => new Table(true).Put(lk, Datum.Nil)), "EQ refuse les clés liste");
        Check(Throws(() => t.Put(Datum.OfBox("B"), Datum.Nil)), "boîte refusée comme clé");

        // boîtes et clear
        var tb = new Table(false);
        tb.Put(Datum.OfInt(1), Datum.OfBox("B1"));
        tb.Put(Datum.OfInt(2), Datum.OfBox("B2"));
        tb.Put(Datum.OfInt(2), Datum.OfInt(5));
        var boxes = tb.Clear();
        Check(boxes.Count == 1 && boxes[0] == "B1" && tb.Count == 0, "clear rend les boîtes à délier");
        Check(new Table(false).Clear().Count == 0, "clear table vide");

        // entries
        var te = new Table(false);
        for (int i = 0; i < 100; i++) te.Put(Datum.OfInt(i), Datum.OfInt(i * i));
        long sum = 0; foreach (var kv in te.Entries()) sum += kv.Value.Int - kv.Key.Int * kv.Key.Int;
        Check(te.Entries().Length == 100 && sum == 0, "entries");

        // registre
        int id = Registry.Create(false);
        Check(Registry.Find(id).Count == 0, "registre create/find");
        Registry.Free(id);
        Check(Throws(() => Registry.Find(id)), "registre free");

        // complexité : temps par opération ~ constant quand n est multiplié par 8
        double perOp1 = PerOp(50000), perOp2 = PerOp(400000);
        Console.WriteLine("  put+get+rem : {0:F0} ns/op (n=50k)  {1:F0} ns/op (n=400k)", perOp1, perOp2);
        Check(perOp2 < perOp1 * 4 + 500, "put/get/rem en O(1) amorti");
        double cl1 = ClearTime(50000), cl2 = ClearTime(800000);
        Console.WriteLine("  clear : {0:F4} ms (n=50k)  {1:F4} ms (n=800k)", cl1, cl2);
        Check(cl2 < cl1 + 5.0, "clear en O(1) sans boîtes");

        Console.WriteLine("Total: {0}  FAIL: {1}", total, fails);
        return fails == 0 ? 0 : 1;
    }

    static double PerOp(int n)
    {
        var t = new Table(false);
        var keys = new Datum[n];
        for (int i = 0; i < n; i++) keys[i] = Datum.OfStr("key-" + i);
        var sw = Stopwatch.StartNew();
        for (int i = 0; i < n; i++) t.Put(keys[i], Datum.OfInt(i));
        for (int i = 0; i < n; i++) t.Get(keys[i]);
        for (int i = 0; i < n; i++) t.Remove(keys[i]);
        sw.Stop();
        return sw.Elapsed.TotalMilliseconds * 1e6 / (3.0 * n);
    }

    static double ClearTime(int n)
    {
        var t = new Table(false);
        for (int i = 0; i < n; i++) t.Put(Datum.OfInt(i), Datum.OfInt(i));
        var sw = Stopwatch.StartNew();
        t.Clear();
        sw.Stop();
        return sw.Elapsed.TotalMilliseconds;
    }
}
