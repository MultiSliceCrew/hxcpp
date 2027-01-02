package file;

import hxcpp.FileTree;
import sys.FileSystem;
import sys.io.File;
import utest.Assert;
import utest.Test;

class TestFileTree extends Test
{
   static final ROOT = 'bin/tree';

   public function setup()
   {
      FileTree.remove(ROOT);
      FileTree.make('$ROOT/one/ção/deep');
      FileSystem.createDirectory('$ROOT/one/empty');
      File.saveContent('$ROOT/one/a.txt', 'abc');
      File.saveContent('$ROOT/one/ção/b.txt', 'hello');
      File.saveContent('$ROOT/one/ção/deep/c.txt', '');
   }

   public function teardown()
   {
      FileTree.remove(ROOT);
   }

   static function sorted(list:Array<String>):Array<String>
   {
      list.sort(Reflect.compare);
      return list;
   }

   public function testList()
   {
      Assert.same(['a.txt', 'ção/b.txt', 'ção/deep/c.txt'], sorted(FileTree.files('$ROOT/one')));
      final entries = FileTree.entries('$ROOT/one');
      Assert.same(['empty', 'ção', 'ção/deep'], sorted([for (entry in entries) if (entry.folder) entry.path]));
      Assert.equals(5.0, entries.filter(entry -> entry.path == 'ção/b.txt')[0].size);
      Assert.equals(3, FileTree.entries('$ROOT/one', false).length);
      Assert.equals(8.0, FileTree.size('$ROOT/one'));
      Assert.equals(3.0, FileTree.size('$ROOT/one/a.txt'));
      Assert.same([], FileTree.files('$ROOT/nothing'));
   }

   #if !windows
   public function testLinks()
   {
      File.saveContent('$ROOT/outside.txt', 'x');
      FileTree.make('$ROOT/linked');
      Assert.equals(0, Sys.command('ln', ['-s', '../one', '$ROOT/linked/folder']));
      Sys.command('ln', ['-s', '.', '$ROOT/linked/loop']);
      Assert.isTrue(FileTree.files('$ROOT/linked').indexOf('folder/ção/b.txt') >= 0);
      Assert.isTrue(FileTree.remove('$ROOT/linked'));
      Assert.isTrue(FileSystem.exists('$ROOT/one/ção/b.txt'));
   }
   #end

   public function testCopyMoveRemove()
   {
      Assert.isTrue(FileTree.copy('$ROOT/one', '$ROOT/two/copy'));
      Assert.equals('hello', File.getContent('$ROOT/two/copy/ção/b.txt'));
      Assert.isTrue(FileSystem.isDirectory('$ROOT/two/copy/empty'));
      File.saveContent('$ROOT/one/a.txt', 'changed');
      FileTree.copy('$ROOT/one', '$ROOT/two/copy', false);
      Assert.equals('abc', File.getContent('$ROOT/two/copy/a.txt'));
      FileTree.copy('$ROOT/one', '$ROOT/two/copy');
      Assert.equals('changed', File.getContent('$ROOT/two/copy/a.txt'));
      Assert.isTrue(FileTree.move('$ROOT/two/copy', '$ROOT/three/moved'));
      Assert.isFalse(FileSystem.exists('$ROOT/two/copy'));
      Assert.isTrue(FileTree.remove('$ROOT/three'));
      Assert.isFalse(FileSystem.exists('$ROOT/three'));
      Assert.isFalse(FileTree.move('$ROOT/nothing', '$ROOT/four'));
   }
}
