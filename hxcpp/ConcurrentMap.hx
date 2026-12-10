package hxcpp;

#if cpp
import haxe.ds.StringMap;

class ConcurrentMap<V>
{
   public var length(get, never):Int;

   var lock:RwLock = new RwLock();
   var map:StringMap<V> = new StringMap<V>();
   var count:Int = 0;

   public function new() {}

   function get_length():Int
   {
      lock.acquireRead();
      var value = count;
      lock.releaseRead();
      return value;
   }

   public function get(key:String):Null<V>
   {
      lock.acquireRead();
      var value = map.get(key);
      lock.releaseRead();
      return value;
   }

   public function exists(key:String):Bool
   {
      lock.acquireRead();
      var value = map.exists(key);
      lock.releaseRead();
      return value;
   }

   public function set(key:String, value:V):Void
   {
      lock.acquireWrite();
      if (!map.exists(key)) count++;
      map.set(key, value);
      lock.releaseWrite();
   }

   public function setIfAbsent(key:String, value:V):Bool
   {
      lock.acquireWrite();
      var added = !map.exists(key);
      if (added)
      {
         map.set(key, value);
         count++;
      }
      lock.releaseWrite();
      return added;
   }

   public function remove(key:String):Bool
   {
      lock.acquireWrite();
      var removed = map.remove(key);
      if (removed) count--;
      lock.releaseWrite();
      return removed;
   }

   public function getOrCreate(key:String, create:Void->V):V
   {
      lock.acquireRead();
      if (map.exists(key))
      {
         var found = map.get(key);
         lock.releaseRead();
         return found;
      }
      lock.releaseRead();
      lock.acquireWrite();
      if (map.exists(key))
      {
         var found = map.get(key);
         lock.releaseWrite();
         return found;
      }
      var created:V;
      try
      {
         created = create();
      }
      catch (e:Dynamic)
      {
         lock.releaseWrite();
         throw e;
      }
      map.set(key, created);
      count++;
      lock.releaseWrite();
      return created;
   }

   public function update(key:String, change:Null<V>->Null<V>):Null<V>
   {
      lock.acquireWrite();
      var existed = map.exists(key);
      var next:Null<V>;
      try
      {
         next = change(map.get(key));
      }
      catch (e:Dynamic)
      {
         lock.releaseWrite();
         throw e;
      }
      if (next == null)
      {
         if (existed)
         {
            map.remove(key);
            count--;
         }
      }
      else
      {
         if (!existed) count++;
         map.set(key, next);
      }
      lock.releaseWrite();
      return next;
   }

   public function keys():Array<String>
   {
      lock.acquireRead();
      var result = [for (key in map.keys()) key];
      lock.releaseRead();
      return result;
   }

   public function values():Array<V>
   {
      lock.acquireRead();
      var result = [for (value in map) value];
      lock.releaseRead();
      return result;
   }

   public function snapshot():Map<String, V>
   {
      lock.acquireRead();
      var result = map.copy();
      lock.releaseRead();
      return result;
   }

   public function clear():Void
   {
      lock.acquireWrite();
      map.clear();
      count = 0;
      lock.releaseWrite();
   }
}
#end
