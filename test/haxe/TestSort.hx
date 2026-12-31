import utest.Test;
import utest.Assert;

class SortData
{
   public var value:Int;
   public var id:Int;
   static var ids = 0;

   public function new()
   {
      value = Std.int(Math.random()*500);
      id = ids++;
   }
}

class TestSort extends Test
{
   public function testObjects()
   {
      var tests = new Array<SortData>();
      for(i in 0...100000)
         tests.push( new SortData() );

      var sorted = tests.copy();
      sorted.sort( function(a,b) return a.value - b.value );

      for(i in 1...sorted.length)
      {
         if (sorted[i].value < sorted[i-1].value)
            throw "Index out of order";
         if (sorted[i].value == sorted[i-1].value &&
               sorted[i].id <= sorted[i-1].id )
            throw "Not stable sort";
      }

      var sorted = tests.copy();
      var compares = 0;
      sorted.sort( function(a,b) {
          // Churn some GC
          var array = new Array<Int>();
          compares++;
          array.push(a.value);
          array.push(b.value);
          return array[0] < array[1] ? 1 : array[0] > array[1] ? -1 : 0;
       });

      //Sys.println("\nCompares per log elements:" + (compares/(tests.length*Math.log(tests.length))));

      for(i in 1...sorted.length)
      {
         if (sorted[i].value > sorted[i-1].value)
            throw "Index out of order";
         if (sorted[i].value == sorted[i-1].value &&
               sorted[i].id <= sorted[i-1].id )
            throw "Not stable sort";
      }

      Assert.pass();
   }

   public function testNearlySortedKeepsOrder()
   {
      for(size in [0, 1, 2, 12, 40, 254, 255, 256, 257, 1000])
      {
         for(changed in [0, 1, 3, size >> 2, size])
         {
            var items = [ for(i in 0...size) { value: i < size - changed ? i : (i * 7919) % (size + 1), at: i } ];
            items.sort( (a, b) -> a.value - b.value );
            var ordered = true;
            for(i in 1...size)
            {
               var before = items[i - 1];
               var after = items[i];
               if (before.value > after.value || (before.value == after.value && before.at > after.at)) ordered = false;
            }
            Assert.isTrue(ordered);
         }
      }
   }

   public function testFindObjects()
   {
      var wanted = new Finder(3);
      var call = (x:Int) -> x;
      var list:Array<Dynamic> = [1, 'two', null, wanted, 3.5, Math.NaN, call, true, {a: 1}, new Finder(3)];
      Assert.equals(0, list.indexOf(1));
      Assert.equals(1, list.indexOf('tw' + 'o'));
      Assert.equals(2, list.indexOf(null));
      Assert.equals(3, list.indexOf(wanted));
      Assert.equals(3, list.lastIndexOf(wanted));
      Assert.equals(-1, list.indexOf(wanted, 4));
      Assert.equals(4, list.indexOf(3.5));
      Assert.equals(-1, list.indexOf(Math.NaN));
      Assert.equals(6, list.indexOf(call));
      Assert.isFalse(list.contains(new Finder(3)));
      Assert.isTrue(list.remove(wanted));
      Assert.isFalse(list.remove(wanted));
      Assert.equals(9, list.length);
   }
}

private class Finder
{
   public var value:Int;

   public function new(value:Int)
   {
      this.value = value;
   }
}
