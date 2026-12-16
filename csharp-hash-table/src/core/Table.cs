// Table.cs --- Table de hachage (clés Datum -> valeurs Datum) et registre.
//
// Complexités : Get, Put, Remove, Clear en O(1) amorti (Clear est O(1)
// tant qu'aucune valeur « boîte » n'est présente, voir Clear) ; Entries en O(n).
using System;
using System.Collections.Generic;

namespace CsHashTable
{
    public sealed class Table
    {
        private Dictionary<Datum, Datum> map = new Dictionary<Datum, Datum>();
        public readonly bool Eq;
        private int boxCount;

        public Table(bool eq) { Eq = eq; }

        public int Count { get { return map.Count; } }

        private void CheckKey(Datum key)
        {
            if (key.Kind == Kind.Box)
                throw new ArgumentException("une boîte ne peut pas servir de clé");
            if (Eq && key.Kind == Kind.List)
                throw new ArgumentException("clé liste : le test EQ n'est pas admis (utiliser EQUAL)");
        }

        // Valeur associée, ou null si la clé est absente.
        public Datum Get(Datum key)
        {
            CheckKey(key);
            Datum v;
            return map.TryGetValue(key, out v) ? v : null;
        }

        // Retourne l'ancienne valeur, ou null si la clé était absente.
        public Datum Put(Datum key, Datum value)
        {
            CheckKey(key);
            Datum old;
            bool had = map.TryGetValue(key, out old);
            map[key] = value;
            if (value.Kind == Kind.Box) boxCount++;
            if (had && old.Kind == Kind.Box) boxCount--;
            return had ? old : null;
        }

        public Datum Remove(Datum key)
        {
            CheckKey(key);
            Datum old;
            if (!map.TryGetValue(key, out old)) return null;
            map.Remove(key);
            if (old.Kind == Kind.Box) boxCount--;
            return old;
        }

        // Vide la table. Retourne les noms des symboles-boîtes à libérer côté
        // Lisp. O(1) si la table ne contient aucune boîte ; sinon O(n), le
        // parcours étant inévitable pour dire au Lisp quels symboles délier.
        public List<string> Clear()
        {
            var boxes = new List<string>();
            if (boxCount > 0)
                foreach (var v in map.Values)
                    if (v.Kind == Kind.Box) boxes.Add(v.Str);
            map = new Dictionary<Datum, Datum>();
            boxCount = 0;
            return boxes;
        }

        // Instantané (les mutations pendant le parcours Lisp restent sûres).
        public KeyValuePair<Datum, Datum>[] Entries()
        {
            var a = new KeyValuePair<Datum, Datum>[map.Count];
            int i = 0;
            foreach (var kv in map) a[i++] = kv;
            return a;
        }
    }

    public static class Registry
    {
        private static readonly Dictionary<int, Table> tables = new Dictionary<int, Table>();
        private static int next = 0;

        public static int Create(bool eq)
        {
            int id = ++next;
            tables[id] = new Table(eq);
            return id;
        }

        public static Table Find(int id)
        {
            Table t;
            if (!tables.TryGetValue(id, out t))
                throw new ArgumentException("table inconnue ou déjà libérée : " + id);
            return t;
        }

        public static List<string> Free(int id)
        {
            var boxes = Find(id).Clear();
            tables.Remove(id);
            return boxes;
        }

        public static int LiveCount { get { return tables.Count; } }
    }
}
