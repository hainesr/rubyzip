# frozen_string_literal: true

require_relative 'test_helper'

class Zip64SupportTest < Minitest::Test
  TEST_FILE = File.join(File.dirname(__FILE__), 'data', 'zip64-sample.zip')

  def test_open_zip64_file
    zip_file = ::Zip::File.open(TEST_FILE)
    assert(!zip_file.nil?)
    assert(zip_file.entries.count == 2)
    test_rb = zip_file.entries.find { |x| x.name == 'test.rb' }
    assert(test_rb.size == 482)
    assert(test_rb.compressed_size == 229)
  end

  # A size or offset of 0xFFFFFFFF in a header means that its real value is
  # in the Zip64 extra field, so an entry is rejected if that is missing.
  def test_zip64_field_missing_cdir_compressed_size_is_rejected
    zip = zip64_zip
    shrink_zip64_field(zip, cdir_offset(zip), local: false)

    assert_zip64_entry_rejected('compressed size') { Zip::File.open_buffer(zip) }
  end

  def test_zip64_field_missing_cdir_local_header_offset_is_rejected
    zip = zip64_zip
    zip[cdir_offset(zip) + 42, 4] = [0xFFFFFFFF].pack('V')

    assert_zip64_entry_rejected('local header offset') { Zip::File.open_buffer(zip) }
  end

  def test_zip64_field_missing_local_compressed_size_is_rejected
    zip = zip64_zip
    shrink_zip64_field(zip, 0, local: true)

    assert_zip64_entry_rejected('compressed size') do
      Zip::InputStream.open(StringIO.new(zip), &:get_next_entry)
    end
  end

  # With Zip64 write support off, a Zip64 field that is already there must
  # still be filled in, so that the local header's size markers have data.
  def test_existing_zip64_field_filled_with_write_support_off
    zip = zip64_zip
    compressed_size = Zip::File.open_buffer(zip).entries.first.compressed_size

    # Leave only the uncompressed size in the central directory Zip64 field.
    offset = cdir_offset(zip)
    shrink_zip64_field(zip, offset, local: false)
    zip[offset + 20, 4] = [compressed_size].pack('V')

    Zip.write_zip64_support = false
    zf = Zip::File.open_buffer(zip)
    zf.get_output_stream('b.txt') { |os| os << 'world' }
    out = zf.write_buffer(StringIO.new).string

    Zip::InputStream.open(StringIO.new(out)) do |zis|
      %w[a.txt hello b.txt world].each_slice(2) do |name, content|
        entry = zis.get_next_entry
        assert_equal(name, entry.name)
        assert_equal(content.bytesize, entry.size)
        assert_equal(content, zis.read)
      end
      assert_nil(zis.get_next_entry)
    end

    Zip::File.open_buffer(out) do |zip_file|
      assert_equal('hello', zip_file.read('a.txt'))
      assert_equal('world', zip_file.read('b.txt'))
    end
  ensure
    Zip.reset!
  end

  def test_local_zip64_field_with_one_size_filled_with_write_support_off
    [:original_size, :compressed_size].each do |size|
      Zip.write_zip64_support = false
      entry = Zip::Entry.new('f.zip', 'a.txt', size: 5, compressed_size: 5, crc: 1)
      entry.extra.create(:zip64).send(:"#{size}=", 5)

      io = StringIO.new(+'')
      entry.write_local_entry(io)
      io << 'hello'
      io.rewind

      read = Zip::Entry.read_local_entry(io)
      assert_equal(5, read.size)
      assert_equal(5, read.compressed_size)
      assert_equal(5, read.extra[:zip64].original_size)
      assert_equal(5, read.extra[:zip64].compressed_size)
    end
  ensure
    Zip.reset!
  end

  private

  def assert_zip64_entry_rejected(missing, &block)
    error = assert_raises(Zip::InvalidEntryError, &block)
    assert_equal('a.txt', error.entry_name)
    assert_equal("Entry 'a.txt' cannot be read: Zip64 extra field is missing the #{missing}.", error.message)
  end

  # Write a zip with a single small entry, which has a Zip64 extra field
  # holding both of its sizes in both its local and central directory headers.
  def zip64_zip
    Zip.write_zip64_support = true
    Zip::OutputStream.write_buffer(StringIO.new) do |zos|
      zos.put_next_entry('a.txt')
      zos << 'hello'
    end.string
  ensure
    Zip.reset!
  end

  def cdir_offset(zip)
    zip.index([Zip::CENTRAL_DIRECTORY_ENTRY_SIGNATURE].pack('V'))
  end

  # Shrink the Zip64 extra field of the header at `offset` so that it only
  # holds the uncompressed size; the rest of its data becomes an unknown field.
  def shrink_zip64_field(zip, offset, local:)
    name_length_at, header_length = local ? [26, 30] : [28, 46]
    extra = offset + header_length + zip[offset + name_length_at, 2].unpack1('v')
    assert_equal("\x01\x00\x10\x00".b, zip[extra, 4])

    zip[extra + 2, 2] = [8].pack('v')
  end
end
