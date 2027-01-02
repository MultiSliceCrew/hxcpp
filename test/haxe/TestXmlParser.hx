import utest.Test;
import utest.Assert;

class TestXmlParser extends Test
{
   static final PIECES = ['<', '>', '/', 'a', 'b', ' ', '"', '=', '&', ';', 'amp', '#', '!', '--', '?', '[CDATA[', ']]>', 'é', '\n', '<a>', '</a>', '<b x="1">', '</b>', '<c/>', "'", 'lt', '#65'];

   static function describe(node:Xml):String
   {
      return switch (node.nodeType)
      {
         case Document: '[' + [for (child in node) describe(child)].join(',') + ']';
         case Element: '<' + node.nodeName + '{' + [for (name in node.attributes()) name + '=' + node.get(name)].join('|') + '}' + [for (child in node) describe(child)].join(',') + '>';
         case kind: kind + ':' + node.nodeValue;
      }
   }

   static function parse(text:String, strict:Bool, careful:Bool):String
   {
      try
      {
         if (!careful) return describe(haxe.xml.Parser.parse(text, strict));
         final document = Xml.createDocument();
         @:privateAccess haxe.xml.Parser.doParse(text, strict, 0, document);
         return describe(document);
      }
      catch (e:Dynamic)
      {
         return 'error ' + Std.string(e);
      }
   }

   public function testSameResult()
   {
      final texts = ['', '<a/>', '<a></a>', '<a></ a>', '<a b="1" b="2"/>', '<?xml version="1.0"?>\n<a b=\'&lt;&#233;\'>ção &amp; <!-- c --><![CDATA[<x>]]></a>\n', '<!DOCTYPE html><a/>', '<a>&foo;</a>', '<a>x', '<a b="日本語"/>'];
      var seed = 7;
      function next(limit:Int):Int
      {
         seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF;
         return (seed >> 8) % limit;
      }
      for (i in 0...20000)
         texts.push([for (k in 0...1 + next(12)) PIECES[next(PIECES.length)]].join(''));
      var different = [];
      for (text in texts)
         for (strict in [false, true])
            if (parse(text, strict, true) != parse(text, strict, false)) different.push(text);
      Assert.same([], different);
   }

   public function testParents()
   {
      final root = Xml.parse('<a><b c="1"/><b c="2"/></a>').firstElement();
      Assert.equals('1,2', [for (node in root.elementsNamed('b')) node.get('c')].join(','));
      for (node in root.elements())
         Assert.equals(root, node.parent);
   }
}
