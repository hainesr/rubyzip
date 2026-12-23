# frozen_string_literal: true

module Zip
  # Info-ZIP Extra for AES encryption
  class ExtraField::AES < ExtraField::Generic # :nodoc:
    attr_accessor :vendor_version, :vendor_id, :encryption_strength, :compression_method

    HEADER_ID = [0x9901].pack('v')
    register_map

    def initialize(binstr = nil)
      @vendor_version = nil
      @vendor_id = nil
      @encryption_strength = nil
      @compression_method = nil
      binstr && merge(binstr)
    end

    def ==(other)
      @vendor_version == other.vendor_version &&
        @vendor_id == other.vendor_id &&
        @encryption_strength == other.encryption_strength &&
        @compression_method == other.compression_method
    end

    # Keep the first value seen for each attribute. Zip::File checks the
    # central directory record when it is read, and merges the local record
    # afterwards, so this stops a later record from replacing checked values.
    def merge(binstr)
      return if binstr.empty?

      size, content = initial_parse(binstr)
      (size && content) || return

      vendor_version, vendor_id, strength, compression_method = content.unpack('va2Cv')
      @vendor_version = vendor_version if @vendor_version.nil?
      @vendor_id = vendor_id if @vendor_id.nil?
      @encryption_strength = strength if @encryption_strength.nil?
      @compression_method = compression_method if @compression_method.nil?
    end

    # We can never suppress the AES extra field as it is needed to read the file.
    def suppress?
      false
    end

    # The AES extra field is never skipped when writing: the entry's headers
    # say that it is AES-encrypted, and its data cannot be decrypted without
    # this field. Instead, an incomplete or unsupported AES extra field is
    # rejected when it is read (see `Entry#parse_aes_extra`).
    def valid?
      true
    end

    def pack_for_local
      [@vendor_version, @vendor_id,
       @encryption_strength, @compression_method].pack('va2Cv')
    end

    def pack_for_c_dir
      pack_for_local
    end
  end
end
